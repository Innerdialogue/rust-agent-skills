# Auto-Vectorization Checklist

How to tell whether a loop vectorized, and how to reshape it so LLVM can vectorize it.

## Inspect the Code

```sh
cargo install cargo-show-asm

# List functions available to inspect
cargo asm --release --lib

# Show one function
cargo asm --release --lib mycrate::kernels::dot

# Compare with a CPU target
RUSTFLAGS="-C target-cpu=native" cargo asm --release --lib mycrate::kernels::dot

# Emit LLVM IR instead, to see vectorizer remarks context
cargo rustc --release --lib -- --emit=llvm-ir
```

Compiler remarks about vectorization (`-C llvm-args=--pass-remarks=loop-vectorize`) require a compiler built with LLVM remarks support and are not always available; assembly inspection is the reliable fallback.

Make sure the function is not inlined away or optimized out in the inspected build. Inspect through a public function that takes slices, or add `#[inline(never)]` temporarily (remove it afterwards).

## What to Look For

| Observation | Interpretation |
|---|---|
| Packed registers and instructions (`xmm`/`ymm`, `paddd`, `pmulld`, `addps`, AArch64 `ld1`/`add v`) | vectorized |
| One element loaded per iteration with general-purpose registers | scalar |
| Conditional jump to a panic path inside the loop (`panic_bounds_check`) | bounds checks remain |
| A chain where each iteration depends on the previous sum in one register | loop-carried dependency |
| Calls inside the loop body | call not inlined; blocks vectorization |
| Separate scalar loop after the main loop | tail handling; normal |

## Checklist for Vectorizable Loops

- [ ] Data is contiguous (`&[T]`, `Vec<T>`, arrays), not `LinkedList`, `VecDeque` across its split, or pointer-linked nodes
- [ ] Loop bounds are known and equal across all slices accessed
- [ ] Access is sequential, unit stride
- [ ] No indexing that the compiler must prove in bounds; prefer iterators, `zip`, `chunks_exact`
- [ ] No early exit or data-dependent control flow that prevents predication
- [ ] No calls that fail to inline
- [ ] No aliasing between written outputs and inputs, unless disjointness is visible (distinct slices, `split_at_mut`)
- [ ] Reductions use operations the compiler can reorder, or multiple accumulators where acceptable
- [ ] Element type is supported (integers, `f32`, `f64`); `bool` slices are bytes but operations differ

## Patterns

### Upfront slicing to equal lengths

```rust
// Before: different lengths force checks or panic paths
pub fn saxpy(a: f32, x: &[f32], y: &mut [f32]) {
    for i in 0..x.len() {
        y[i] = a * x[i] + y[i];
    }
}

// After
pub fn saxpy(a: f32, x: &[f32], y: &mut [f32]) {
    assert!(y.len() >= x.len());
    let x = &x[..x.len()];
    let y = &mut y[..x.len()];
    for (yi, xi) in y.iter_mut().zip(x) {
        *yi = a * xi + *yi;
    }
}
```

### Fixed-size arrays from chunks

```rust
pub fn max_abs(xs: &[f32]) -> f32 {
    let mut best = [0.0f32; 8];
    let mut chunks = xs.chunks_exact(8);
    for c in &mut chunks {
        let c: &[f32; 8] = c.try_into().unwrap();
        for (b, &x) in best.iter_mut().zip(c) {
            *b = b.max(x.abs());
        }
    }
    let tail = chunks.remainder().iter().fold(0.0f32, |m, x| m.max(x.abs()));
    best.iter().fold(tail, |m, &b| m.max(b))
}
```

Converting a chunk to `&[f32; 8]` tells the compiler the exact length. `try_into().unwrap()` on an exact chunk cannot fail; the check is optimized away.

### Disjoint outputs with split_at_mut

```rust
pub fn split_sum_diff(data: &mut [f32], n: usize) {
    let (left, right) = data.split_at_mut(n);
    for (l, r) in left.iter_mut().zip(right.iter()) {
        *l += *r;
    }
}
```

### Counting with a branch-free predicate

```rust
// Branch converts to a mask or select, which vectorizes well
pub fn count_positive(xs: &[i32]) -> usize {
    xs.iter().map(|&x| (x > 0) as usize).sum()
}
```

### Byte search

For finding a byte, the standard library and well-optimized crates already use vectorized searches. Prefer `slice::iter().position(...)`, `memchr`-style crates, or slice methods before writing your own.

## Common Blockers and Responses

| Blocker | Response |
|---|---|
| Bounds checks inside indexed loops | iterators, `zip`, upfront slicing, `chunks_exact` |
| Loop-carried dependency in reduction | multiple accumulators (check float tolerance) |
| Early `break` on match | accept scalar, or use library search |
| Conditional stores with side effects | split into mask computation and write |
| Unknown aliasing via raw pointers | restructure to safe disjoint borrows |
| Small, fixed lengths | full unrolling may be better; measure |
| `opt-level = "z"` or `"s"` | size optimization can reduce vectorization; check release profile |

## Benchmarking Notes

- Use a range of lengths, including non-multiples of 4, 8, 16, and 32.
- Keep inputs in cache for compute-bound comparisons, and also test large inputs for memory-bound behaviour.
- Use `std::hint::black_box` on inputs and outputs to prevent elimination.
- Compare against run-to-run variance; small differences are noise.
