---
name: rust-simd-and-autovectorization
description: Speed up Rust numeric and byte-processing loops by making LLVM auto-vectorize them, and decide when explicit SIMD is justified. Use when a hot loop over slices, arrays, or chunks is scalar in release assembly, when inspecting output with cargo-show-asm or --emit=asm, when choosing between iterators, chunks_exact, zip, and upfront slicing to remove bounds checks, when configuring target-cpu or #[target_feature] runtime dispatch with is_x86_feature_detected!, or when considering the wide crate, std::arch intrinsics, or nightly std::simd.
---

# Rust SIMD and Auto-Vectorization

## Overview

Most data-parallel loops should be written so the compiler vectorizes them, not hand-written with SIMD intrinsics. LLVM auto-vectorizes simple, predictable loops over contiguous data when it can prove there are no bounds-check branches, no loop-carried dependencies it cannot handle, and no aliasing it cannot rule out. Explicit SIMD is a last step, justified only when profiling shows the loop is hot, assembly shows it stayed scalar, and reshaping the loop did not help.

**Core principle:** measure first, inspect the generated code, prefer safe portable code, and treat every `unsafe` SIMD path as a portability and correctness risk that needs tests on each supported target.

## When to Use

- A profile shows a tight loop over numbers or bytes (sums, dots, comparisons, searches, transforms, checksums) taking significant time.
- Release assembly for that loop shows scalar instructions where packed instructions are expected.
- You are deciding between `target-cpu=native`, baseline targets, and runtime feature detection.
- Someone proposes `std::arch` intrinsics, `wide`, or `std::simd`.

**When NOT to use:**

- No measurement shows the loop is hot.
- The loop is memory-bound on large data; vectorization helps less once memory bandwidth saturates, and layout or allocation changes may matter more.
- The work is dominated by branches, parsing with variable-length tokens, pointer chasing, or I/O.
- The code is not yet correct or tested.

## Workflow

```text
1. CONTRACT  -> lock results with tests, including tails, empty input, and edge values
2. MEASURE   -> benchmark the hot loop in --release on the deployment target
3. INSPECT   -> view assembly (cargo-show-asm or --emit=asm); is the loop scalar?
4. RESHAPE   -> iterators, zip, chunks_exact, upfront slicing, split reductions; re-inspect
5. TARGET    -> if still scalar, consider target features or runtime dispatch
6. EXPLICIT  -> only if justified: wide (stable), std::arch, or nightly std::simd
7. VERIFY    -> same tests on every supported target + benchmark + assembly check
```

### 1. Lock the contract

Tests must cover: empty slices, lengths below one vector width, lengths that leave a tail, maximum and minimum element values (overflow behaviour), NaN handling for floats, and equality of results with the original implementation.

Floating-point reductions can change results when reordered (vectorized sums add in a different order). If bit-exact results are required, say so; otherwise test with a tolerance.

### 2. Measure in release

```sh
cargo bench            # criterion or the project's harness
RUSTFLAGS="-C target-cpu=native" cargo bench   # only for local comparison, not for shipping portable binaries
```

Record target triple, CPU, toolchain, and flags. Benchmark the actual input sizes.

### 3. Inspect assembly

```sh
cargo install cargo-show-asm
cargo asm --release --lib <crate>::<module>::<function>
cargo asm --release --lib <crate>::<module>::<function> --intel

# or without extra tools
cargo rustc --release --lib -- --emit=asm
ls target/release/deps/*.s
```

Signs of vectorization: packed registers (`xmm`/`ymm`/`zmm` on x86-64, `v` registers on AArch64) and packed instructions (`paddd`, `mulps`, `vpaddd`, `add v0.4s`). Signs of a scalar loop: one element per iteration, compare-and-branch pairs for bounds checks (`cmp`/`jae` jumping to a panic path), or calls to `panic_bounds_check`.

Details: [references/autovectorization-checklist.md](references/autovectorization-checklist.md).

### 4. Reshape the loop

#### 4a. Iterate instead of indexing

```rust
// Before: indexed access; bounds checks may remain if the compiler cannot prove lengths
pub fn sum_products_indexed(a: &[f32], b: &[f32]) -> f32 {
    let mut acc = 0.0;
    for i in 0..a.len() {
        acc += a[i] * b[i];
    }
    acc
}

// After: zip removes indexing; upfront slicing fixes lengths so checks are eliminated
pub fn sum_products(a: &[f32], b: &[f32]) -> f32 {
    let n = a.len().min(b.len());
    let a = &a[..n];
    let b = &b[..n];
    a.iter().zip(b).map(|(x, y)| x * y).sum()
}
```

The indexed version panics when `b` is shorter than `a`; the zipped version processes the common prefix. If panic-on-mismatch is part of the contract, assert lengths first: `assert_eq!(a.len(), b.len());`.

#### 4b. Process fixed-size chunks

```rust
// Count bytes equal to a needle, accumulating into several partial sums
pub fn count_byte(haystack: &[u8], needle: u8) -> usize {
    let mut counts = [0usize; 4];
    let mut chunks = haystack.chunks_exact(4);
    for c in &mut chunks {
        for (k, &b) in c.iter().enumerate() {
            counts[k] += (b == needle) as usize;
        }
    }
    let tail: usize = chunks.remainder().iter().filter(|&&b| b == needle).count();
    counts.iter().sum::<usize>() + tail
}
```

`chunks_exact(N)` gives the compiler slices of known length `N`, which removes per-element checks inside the chunk. Handle the remainder explicitly.

#### 4c. Slice upfront to a known length

```rust
pub fn add_into(dst: &mut [f32], src: &[f32]) {
    let n = dst.len().min(src.len());
    let dst = &mut dst[..n];
    let src = &src[..n];
    for (d, s) in dst.iter_mut().zip(src) {
        *d += *s;
    }
}
```

#### 4d. Remove loop-carried dependencies where the contract allows

A single accumulator creates a dependency chain. Multiple accumulators let the compiler vectorize or interleave, but change floating-point rounding.

```rust
pub fn sum_f32(xs: &[f32]) -> f32 {
    let mut acc = [0.0f32; 8];
    let mut chunks = xs.chunks_exact(8);
    for c in &mut chunks {
        for (a, &x) in acc.iter_mut().zip(c) {
            *a += x;
        }
    }
    let tail: f32 = chunks.remainder().iter().sum();
    acc.iter().sum::<f32>() + tail
}
```

Integer addition is associative, so reordering does not change wrapping or checked results as long as overflow behaviour matches; for debug builds, overflow panics, so keep tests in both modes.

#### 4e. Avoid blockers

- Early exits (`break`, `return`) inside the loop can prevent vectorization; consider a separate search pass or accept scalar code.
- Function calls that cannot be inlined inside the loop.
- Branches with data-dependent side effects or stores.
- Aliasing: writing through a pointer that might overlap the input. Split borrows (`split_at_mut`) so the compiler sees distinct regions.

### 5. Target features

| Approach | Portable binary? | Notes |
|---|---|---|
| Default target (for example `x86-64` baseline = SSE2) | yes | LLVM vectorizes within baseline features |
| `-C target-cpu=native` | no, only CPUs with the build machine's features | good for local benchmarks or fixed fleets |
| `-C target-feature=+avx2` | only CPUs with AVX2 | crashes with illegal instruction elsewhere |
| `#[target_feature(enable = "avx2")]` + runtime detection | yes | compile specialized versions and choose at runtime |

Runtime dispatch pattern:

```rust
pub fn sum_bytes(data: &[u8]) -> u64 {
    #[cfg(target_arch = "x86_64")]
    {
        if std::is_x86_feature_detected!("avx2") {
            // SAFETY: AVX2 support was checked at runtime just above.
            return unsafe { sum_bytes_avx2(data) };
        }
    }
    sum_bytes_scalar(data)
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn sum_bytes_avx2(data: &[u8]) -> u64 {
    sum_bytes_scalar(data) // body compiled with AVX2 enabled; LLVM may vectorize wider
}

pub fn sum_bytes_scalar(data: &[u8]) -> u64 {
    data.iter().map(|&b| u64::from(b)).sum()
}
```

Calling a `#[target_feature]` function on a CPU without that feature is undefined behaviour, so every call site must be guarded by detection or be inside another function with the same feature enabled. Cache detection results if dispatch happens in a hot loop.

### 6. Explicit SIMD, only when justified

Consider explicit SIMD only if all are true:

1. Profiling shows the loop is a significant share of runtime.
2. Assembly shows it is scalar after reshaping.
3. The algorithm maps cleanly to lanes (no complex control flow).
4. Tests and benchmarks cover every supported architecture, including the scalar fallback.

Options:

- **`wide` crate (stable):** safe, portable wrappers over SIMD types with scalar fallbacks.
- **`std::arch` intrinsics:** maximum control, architecture-specific, mostly `unsafe`, needs per-architecture implementations and dispatch.
- **`std::simd` (nightly, portable SIMD):** portable types in the standard library behind a feature gate; do not use in stable-pinned projects.

```rust
// wide crate: portable and safe
use wide::i32x8;

pub fn add_slices(a: &[i32], b: &[i32], out: &mut [i32]) {
    let n = a.len().min(b.len()).min(out.len());
    let mut i = 0;
    while i + 8 <= n {
        let va = i32x8::from(<[i32; 8]>::try_from(&a[i..i + 8]).unwrap());
        let vb = i32x8::from(<[i32; 8]>::try_from(&b[i..i + 8]).unwrap());
        out[i..i + 8].copy_from_slice(&(va + vb).to_array());
        i += 8;
    }
    for j in i..n {
        out[j] = a[j] + b[j];
    }
}
```

Check the `wide` version in use for exact constructor and conversion method names. Dispatch and portability details: [references/explicit-simd-and-dispatch.md](references/explicit-simd-and-dispatch.md).

### 7. Verify

```sh
cargo test --release
cargo test               # debug overflow behaviour
cargo clippy --all-targets -- -D warnings   # optional
```

Run tests for each supported target architecture (CI matrix or cross-testing under emulation where available). Re-run the benchmark and re-inspect assembly.

## Anti-patterns

- Reaching for intrinsics before checking whether the scalar loop already vectorizes.
- Using `-C target-cpu=native` in distributed release builds.
- Calling `#[target_feature]` functions without runtime detection.
- Using `get_unchecked` to "remove bounds checks" before proving safe reshaping fails.
- Benchmarking only lengths that are exact multiples of the vector width, hiding tail bugs.
- Ignoring floating-point reordering when results must match exactly.
- Assuming a speed-up on x86-64 carries over to AArch64 or WASM.

## Stop Rules

- **Stop when the measured budget is met** with safe, portable code.
- **Stop and report** when the loop is memory-bound or dominated by non-vectorizable control flow.
- **Never add `unsafe` SIMD or unchecked indexing** without profiling evidence, documented safety invariants, and tests on each target.
- **Stop and ask** before raising the minimum CPU requirement of shipped binaries.
- **Stop and ask** before adding nightly-only `std::simd` to a stable project.
- **Revert** any change that alters results outside the agreed tolerance.

## Verification Checklist

- [ ] Contract tests cover empty, short, tail, and extreme values
- [ ] Baseline benchmark recorded with target, CPU, toolchain, flags
- [ ] Assembly inspected before and after reshaping
- [ ] Safe reshaping tried before target features or explicit SIMD
- [ ] Runtime dispatch guards every `#[target_feature]` call
- [ ] Scalar fallback exists for unsupported CPUs
- [ ] Tests pass in debug and release on supported targets
- [ ] Before/after benchmark reported, including reverted attempts
