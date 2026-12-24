# Rayon Patterns & Performance Pitfalls

## Core Primitives

- **`par_iter()` / `into_par_iter()` / `par_iter_mut()`:** Data-parallel pipelines over slices, `Vec`, ranges, or maps.
- **`par_chunks(n)` / `par_chunks_mut(n)`:** Best way to amortize scheduling overhead when per-element work is small and to give each worker contiguous cache-friendly slices.
- **`rayon::join(a, b)`:** Divide-and-conquer fork-join (trees, quicksort, mergesort) with minimal overhead.
- **`rayon::scope(|s| ...)`:** Spawn tasks that borrow stack data safely without `'static` or `Arc`.

## Avoiding False Sharing

Two threads writing to different variables on the **same 64-byte cache line** (e.g. `counters[thread_id]` in a `Vec<AtomicU64>`) invalidate each other's L1 cache on every write:
- Prefer `fold(init, ...).reduce(init, ...)` so each thread accumulates in a local stack variable.
- If per-slot atomics are truly required, pad/align each slot to 64 bytes (`#[repr(align(64))] struct Padded(AtomicU64);`).

## Custom Thread Pools

Avoid competing for the global `rayon` pool in libraries or multi-tenant services:

```rust
let pool = rayon::ThreadPoolBuilder::new()
    .num_threads(4)
    .thread_name(|i| format!("cpu-pool-{i}"))
    .build()?;
```
Use `pool.install(|| ...)` when running parallel iterators inside a dedicated pool.
