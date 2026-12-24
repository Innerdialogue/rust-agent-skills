---
name: rust-rayon-data-parallelism
description: Use this when parallelizing CPU-bound Rust workloads with rayon (par_iter, join, scope, custom ThreadPoolBuilder), avoiding false sharing, fine-grained overhead, and thread oversubscription, or bridging rayon with Tokio cleanly via oneshot channels.
---

# Rust Rayon Data Parallelism

Use `rayon` for CPU-bound, data-parallel workloads where independent chunks of work can run across cores via work-stealing. Keep `rayon` strictly for compute—never perform blocking network I/O on `rayon` threads, and never call `rayon` directly inside a Tokio worker without a non-blocking bridge.

## When to Use (and When Not To)

- **Use this skill** when parallelizing CPU-heavy transforms, aggregations, parsing, or divide-and-conquer algorithms with `rayon`, tuning chunk granularity, eliminating false sharing, configuring a dedicated `ThreadPool`, or bridging `rayon` with a Tokio service.
- **Do not use this skill** for:
  - High-concurrency network I/O (use `rust-async-architecture` / `rust-tokio-runtime-and-tasks`).
  - Blocking disk/DB I/O in an async service (use `rust-blocking-in-async`).
  - General single-threaded allocation/algorithm profiling before parallelizing (use `rust-performance-optimization`).

## Core Rules

1. **Benchmark in `--release` before keeping `par_iter()`.** Parallelism has scheduling and synchronization overhead; small slices or trivial per-item work often run **slower** with `par_iter()` than sequential `iter()`.
2. **Control granularity with `par_chunks` / `with_min_len`.** When each element's work is tiny, batch elements into chunks so work-stealing overhead stays negligible.
3. **Eliminate shared mutable contention and false sharing.** Prefer functional reductions (`map` + `reduce` / `fold` + `reduce`) or per-thread accumulators over `Arc<Mutex<...>>` or adjacent `AtomicU64` counters on the same 64-byte cache line. See [references/rayon-patterns-and-pitfalls.md](references/rayon-patterns-and-pitfalls.md).
4. **Never block a Tokio worker waiting on `rayon`.** Bridge `tokio` -> `rayon` by spawning onto a dedicated `rayon::ThreadPool` and awaiting a `tokio::sync::oneshot::Receiver`. See [references/rayon-tokio-bridge.md](references/rayon-tokio-bridge.md).
5. **Prevent thread oversubscription.** When running both Tokio and `rayon` (or nested pools) in one process, size the custom `rayon::ThreadPool` explicitly via `ThreadPoolBuilder::new().num_threads(...)` instead of letting multiple pools each spawn `num_cpus` threads.

## Concrete Before / After Patterns

### Replacing Contended `Mutex` in `par_iter` with `fold` + `reduce`

**Before (threads fight over one `Mutex` on every element—slower than sequential):**
```rust
use rayon::prelude::*;
use std::sync::Mutex;

fn sum_squares(nums: &[u64]) -> u64 {
    let total = Mutex::new(0u64);
    nums.par_iter().for_each(|&x| {
        *total.lock().unwrap() += x * x;
    });
    *total.lock().unwrap()
}
```

**After (lock-free thread-local accumulation with `map().sum()` or `fold` + `reduce`):**
```rust
use rayon::prelude::*;

fn sum_squares(nums: &[u64]) -> u64 {
    nums.par_iter().map(|&x| x * x).sum()
}
```

### Bridging `rayon` with `tokio` Without Blocking Tokio Workers

**Before (blocks the Tokio worker thread until the entire `rayon` computation finishes):**
```rust
async fn compress_batch(items: Vec<Vec<u8>>) -> Vec<Vec<u8>> {
    items.into_par_iter().map(compress_one).collect() // Stalls Tokio worker!
}
```

**After (non-blocking handoff to a dedicated `rayon::ThreadPool` via `oneshot`):**
```rust
use rayon::prelude::*;
use std::sync::Arc;
use tokio::sync::oneshot;

async fn compress_batch(
    pool: Arc<rayon::ThreadPool>,
    items: Vec<Vec<u8>>,
) -> Result<Vec<Vec<u8>>, oneshot::error::RecvError> {
    let (tx, rx) = oneshot::channel();
    pool.spawn(move || {
        let out = items.into_par_iter().map(compress_one).collect();
        let _ = tx.send(out);
    });
    rx.await
}
```

## Anti-Patterns & Stop Rules

- **Performing blocking I/O or awaiting network calls inside `rayon`**—starves the small CPU-sized work-stealing pool.
- **Using `par_iter()` on tiny collections** (e.g. 50 cheap integers) without measuring in `--release`.
- **Sharing a single `Mutex` or unpadded `AtomicUsize` array across `par_iter()` workers**—causes severe lock contention or cache-line bouncing (false sharing).
- **Assuming floating-point `par_iter().sum()` is bit-for-bit deterministic**—parallel tree reduction reorders FP additions; use fixed chunked reduction if exact reproducibility is required.
- **Verification & Budget Mode:** Verify identical outputs against a sequential reference test (`cargo test -p <crate>`), and only claim a speedup after measuring in `--release`. Report all checks honestly as `Passed`, `Failed`, or `Not run`.

## References

- [references/rayon-patterns-and-pitfalls.md](references/rayon-patterns-and-pitfalls.md) — Choosing `par_iter`, `par_chunks`, `join`, `scope`, avoiding false sharing, and custom thread pools.
- [references/rayon-tokio-bridge.md](references/rayon-tokio-bridge.md) — Sizing pools together, `oneshot` handoff, cancellation awareness, and panic propagation.
