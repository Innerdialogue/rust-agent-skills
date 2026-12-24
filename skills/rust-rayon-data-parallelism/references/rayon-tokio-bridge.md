# Bridging Rayon and Tokio Cleanly

## Why Direct `par_iter` Inside `async fn` Hurts

Calling `par_iter()` directly inside a Tokio worker thread blocks that Tokio thread until the entire parallel job finishes—even though `rayon` workers help execute it. Other async tasks queued on that Tokio worker stall.

## Safe Bridge Pattern

1. Create one dedicated `Arc<rayon::ThreadPool>` at startup (sized so `tokio_workers + rayon_threads` does not severely oversubscribe CPU cores).
2. Send work with `pool.spawn(move || { ... })` and return the result over `tokio::sync::oneshot`.
3. **Note on `pool.spawn`:** Closures submitted via `pool.spawn` automatically execute inside `pool`, so nested `par_iter()` calls inside that closure stay on `pool` rather than spilling onto the global rayon pool.

## Cancellation & Panics Across the Bridge

- **Panic handling:** If the `rayon` closure panics, `tx` is dropped and `rx.await` returns `Err(RecvError)`. Catch panics with `std::panic::catch_unwind` inside the closure if you want structured error reporting rather than crashing/logging on the pool thread.
- **Cooperative cancellation:** Dropping `rx` (e.g. client disconnected) does **not** stop the running `rayon` job. For long CPU jobs, periodically check `tx.is_closed()` (or a shared `Arc<AtomicBool>`) and abort early.
