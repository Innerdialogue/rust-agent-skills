# `spawn_blocking`, `block_in_place`, and Cooperative Budgeting

## `spawn_blocking` Pool Limits

- Tokio's blocking pool grows on demand up to `max_blocking_threads` (default `512`).
- Good for **blocking I/O** (threads mostly sleep in the kernel).
- Bad for **unbounded CPU-bound tasks** (512 runnable CPU threads on an 8-core box cause severe thrashing). Gate CPU work with a `rayon` pool sized to core count (or a `Semaphore`).

## Why `block_in_place` Is Rarely the Right Answer

1. Panics on `current_thread` runtimes (including `#[tokio::test]`).
2. Only converts the *current* worker thread into a blocking thread; sibling futures polled on the same task (inside `join!` / `select!`) still stall until `block_in_place` returns.
3. Prefer `spawn_blocking` for blocking I/O and `rayon` + `oneshot` for CPU compute.

## Cooperative Budgeting (`tokio::task::coop`)

Tokio's own primitives (channels, sockets, timers) automatically yield after a per-poll budget (128 ops) so a busy ready channel cannot starve other tasks. Pure Rust loops do **not** consume that budget—if a loop does non-trivial work in memory, either offload it or call `tokio::task::yield_now().await` periodically.
