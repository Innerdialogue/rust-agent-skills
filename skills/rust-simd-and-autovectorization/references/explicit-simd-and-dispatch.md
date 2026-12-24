# Explicit SIMD and Runtime Dispatch

When and how to use target features, runtime detection, and explicit SIMD libraries safely and portably.

## Decision Ladder

1. Safe scalar code shaped for auto-vectorization.
2. Build flags that raise the baseline for a controlled fleet (`target-cpu`), only if all deployment CPUs support it.
3. Runtime dispatch between a baseline version and a `#[target_feature]` version that the compiler vectorizes.
4. Portable explicit SIMD (`wide` on stable; `std::simd` on nightly).
5. Architecture-specific `std::arch` intrinsics with per-target implementations and fallbacks.

Move down the ladder only with profiling evidence and assembly inspection.

## Target Baselines

| Target | Baseline SIMD |
|---|---|
| `x86_64-unknown-linux-gnu` and other x86-64 defaults | SSE2 |
| `aarch64-unknown-linux-gnu`, Apple Silicon | NEON |
| `wasm32-unknown-unknown` | none unless `simd128` enabled |
| 32-bit x86 | SSE2 only if enabled |

Raising the baseline:

```sh
RUSTFLAGS="-C target-cpu=x86-64-v3" cargo build --release   # AVX2-class baseline; not for older CPUs
RUSTFLAGS="-C target-cpu=native" cargo build --release     # build machine only
```

Record any baseline change in release notes and deployment requirements.

## Runtime Detection

```rust
#[cfg(any(target_arch = "x86", target_arch = "x86_64"))]
fn has_avx2() -> bool {
    std::is_x86_feature_detected!("avx2")
}

#[cfg(target_arch = "aarch64")]
fn has_neon() -> bool {
    std::arch::is_aarch64_feature_detected!("neon")
}
```

Detection macros are available only on their architectures; guard them with `cfg`. Detection has a small cost; for tiny inputs or very frequent calls, cache the result in a `OnceLock<bool>` or dispatch once at a higher level.

## Dispatch Skeleton

```rust
use std::sync::OnceLock;

fn avx2_available() -> bool {
    static FLAG: OnceLock<bool> = OnceLock::new();
    *FLAG.get_or_init(|| {
        #[cfg(any(target_arch = "x86", target_arch = "x86_64"))]
        {
            std::is_x86_feature_detected!("avx2")
        }
        #[cfg(not(any(target_arch = "x86", target_arch = "x86_64")))]
        {
            false
        }
    })
}

pub fn count_nonzero(data: &[u8]) -> usize {
    #[cfg(target_arch = "x86_64")]
    {
        if avx2_available() {
            // SAFETY: avx2_available() confirmed AVX2 support on this CPU.
            return unsafe { count_nonzero_avx2(data) };
        }
    }
    count_nonzero_portable(data)
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn count_nonzero_avx2(data: &[u8]) -> usize {
    count_nonzero_portable(data)
}

pub fn count_nonzero_portable(data: &[u8]) -> usize {
    data.iter().filter(|&&b| b != 0).count()
}
```

Rules:

- Every `unsafe` call to a `#[target_feature]` function carries a `// SAFETY:` comment naming the detection that guards it.
- Keep the specialized body safe Rust where possible; enabling a feature lets LLVM use wider instructions without intrinsics.
- Test the portable path explicitly (for example by exposing it to tests) so fallbacks do not rot.

## Explicit SIMD with wide (stable)

```rust
use wide::f32x8;

pub fn scale(xs: &mut [f32], k: f32) {
    let vk = f32x8::splat(k);
    let mut chunks = xs.chunks_exact_mut(8);
    for c in &mut chunks {
        let v = f32x8::from(<[f32; 8]>::try_from(&*c).unwrap());
        c.copy_from_slice(&(v * vk).to_array());
    }
    for x in chunks.into_remainder() {
        *x *= k;
    }
}
```

- `wide` selects implementations per target and falls back to arrays on unsupported targets.
- Check method names against the crate version in `Cargo.lock`.
- Handle tails explicitly and test lengths 0 through at least 2 vector widths.

## std::arch Intrinsics

Use only when higher levels fail and the gain is proven.

```rust
#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "sse2")]
unsafe fn add_f32_sse2(a: &[f32], b: &[f32], out: &mut [f32]) {
    use std::arch::x86_64::*;
    let n = a.len().min(b.len()).min(out.len());
    let mut i = 0;
    while i + 4 <= n {
        // SAFETY: i + 4 <= n and n <= each slice length, so 4-element loads/stores are in bounds;
        // unaligned loads are used because slice pointers may not be 16-byte aligned.
        unsafe {
            let va = _mm_loadu_ps(a.as_ptr().add(i));
            let vb = _mm_loadu_ps(b.as_ptr().add(i));
            _mm_storeu_ps(out.as_mut_ptr().add(i), _mm_add_ps(va, vb));
        }
        i += 4;
    }
    while i < n {
        out[i] = a[i] + b[i];
        i += 1;
    }
}
```

Requirements:

- Document bounds, alignment, and CPU-feature invariants for every unsafe block.
- Provide a portable fallback for every other architecture.
- Test under Miri only where supported; Miri support for SIMD intrinsics is limited, so rely on target tests too.
- In Rust 2024, unsafe operations inside `unsafe fn` bodies require explicit `unsafe` blocks (as shown) under the `unsafe_op_in_unsafe_fn` lint.

## Nightly std::simd

```rust
#![feature(portable_simd)]
use std::simd::f32x8;

pub fn sum8(xs: &[f32; 8]) -> f32 {
    f32x8::from_array(*xs).reduce_sum()
}
```

Portable SIMD is unstable. Use it only in projects that already pin nightly and accept breakage across nightly versions.

## WASM

Enable `simd128` only when the runtime supports it:

```sh
RUSTFLAGS="-C target-feature=+simd128" cargo build --release --target wasm32-unknown-unknown
```

Modules built with `simd128` fail to load on engines without SIMD support. Provide a non-SIMD build if support is uncertain.

## Portability and Safety Stop Rules

- Do not ship binaries requiring CPU features that supported users may lack.
- Do not call feature-gated functions without detection.
- Do not mix results from different SIMD widths in tests that require exact floating-point equality without documenting ordering.
- Keep a scalar reference implementation for differential tests:

```rust
fn count_nonzero(data: &[u8]) -> usize {
    data.iter().filter(|&&b| b != 0).count()
}

#[cfg(test)]
mod tests {
    use super::*;

    // Replace with the crate's dispatched implementation under test.
    use super::count_nonzero;

    fn reference(data: &[u8]) -> usize {
        data.iter().filter(|&&b| b != 0).count()
    }

    #[test]
    fn matches_reference_for_all_lengths() {
        let data: Vec<u8> = (0..131u8).map(|i| i.wrapping_mul(37) % 5).collect();
        for len in 0..data.len() {
            assert_eq!(count_nonzero(&data[..len]), reference(&data[..len]), "len {len}");
        }
    }
}
```

## Review Checklist for SIMD Changes

- [ ] Profiling evidence that the loop is hot
- [ ] Assembly evidence that safe auto-vectorization failed
- [ ] Scalar fallback present and tested
- [ ] Every `unsafe` block has a `// SAFETY:` comment
- [ ] Runtime detection guards feature-specific code
- [ ] Tails, empty inputs, and unaligned inputs tested
- [ ] Tested on each supported architecture or clearly marked untested
- [ ] Benchmark improvement exceeds noise on target hardware
