---
name: rust-blocking-in-async
description: Use this when diagnosing or fixing blocking code inside Rust async tasks—CPU-heavy loops, synchronous filesystem/DB/HTTP calls, std::thread::sleep, or blocking locks starving a Tokio runtime—using spawn_blocking, rayon handoff, cooperative yielding, or async I/O.
---

# Rust Blocking in Async

Tokio uses **cooperative scheduling** on a small pool of worker threads (typically one per CPU core). Any task that runs without yielding for more than a few hundred microseconds to a few milliseconds stalls every other task scheduled on that worker thread.

## When to Use (and When Not To)

- **Use this skill** when async latency spikes under load, timers fire late, health checks time out, or code review reveals `std::fs`, `std::thread::sleep`, sync DB/HTTP drivers, compression, crypto, or heavy parsing inside an `async fn`.
- **Do not use this skill** for:
  - Lock-order deadlocks or `MutexGuard` held across `.await` (use `rust-deadlock-and-lock-contention`).
  - Pure data-parallel CPU pipelines without an async runtime (use `rust-rayon-data-parallelism`).
  - Deciding whether the service should be async at all (use `rust-async-architecture`).

## Core Rules

1. **Follow the ~10–100 microsecond budget rule.** Code between `.await` points should be fast, non-blocking, and bounded. If an operation can take milliseconds (blocking I/O, compression, Argon2/bcrypt, big JSON/image parsing), move it off the Tokio worker thread.
2. **Pick the right offload mechanism for the work type:**
   - **Blocking I/O (sync DB driver, `std::fs`, sync FFI):** `tokio::task::spawn_blocking` (uses Tokio's dedicated blocking thread pool) or switch to a native async driver.
   - **Heavy CPU-bound compute:** offload to a dedicated `rayon` thread pool + `oneshot` channel (so CPU work does not exhaust Tokio's blocking pool or oversubscribe cores). See `rust-rayon-data-parallelism`.
   - **Interruptible long in-memory loops (rare):** insert `tokio::task::yield_now().await` periodically only when offloading is impractical.
3. **Never call `std::thread::sleep` inside `async fn`.** Always use `tokio::time::sleep(...).await`.
4. **Never call `futures::executor::block_on` or `Runtime::block_on` inside a Tokio worker.** It either panics immediately or stalls the worker thread.
5. **Avoid `tokio::task::block_in_place` unless you understand its constraints.** It panics on `current_thread` runtimes (including default `#[tokio::test]`) and cannot move sibling futures inside `tokio::join!` or `select!`.

## Concrete Before / After Patterns

### Offloading Synchronous File Read / Heavy Parsing

**Before (blocks the Tokio worker thread during disk I/O and CPU parsing):**
```rust
async fn load_report(path: PathBuf) -> Result<Report, AppError> {
    let bytes = std::fs::read(&path)?;          // Blocks worker on disk I/O!
    let report = parse_heavy_csv(&bytes)?;      // Blocks worker on CPU!
    Ok(report)
}
```

**After (offloaded to `spawn_blocking` with error propagation):**
```rust
async fn load_report(path: PathBuf) -> Result<Report, AppError> {
    tokio::task::spawn_blocking(move || {
        let bytes = std::fs::read(&path)?;
        let report = parse_heavy_csv(&bytes)?;
        Ok::<_, AppError>(report)
    })
    .await
    .map_err(AppError::TaskJoin)?
}
```
*(Note: `tokio::fs` itself delegates to `spawn_blocking` under the hood; batching several small file ops + parsing into one `spawn_blocking` closure is often faster than many tiny `tokio::fs` calls.)*

### Replacing `std::thread::sleep` with `tokio::time::sleep`

**Before (freezes the entire worker thread for 500 ms):**
```rust
async fn retry_wait() {
    std::thread::sleep(std::time::Duration::from_millis(500));
}
```

**After (yields to the executor so other tasks progress):**
```rust
async fn retry_wait() {
    tokio::time::sleep(std::time::Duration::from_millis(500)).await;
}
```

## Anti-Patterns & Stop Rules

- **Spawning unbounded `spawn_blocking` calls for CPU-bound work**—Tokio's default `max_blocking_threads` is 512, which causes massive thread oversubscription and context-switching thrash under CPU load. Use `rayon` or a `Semaphore` to bound CPU concurrency.
- **Calling `block_in_place` in library code**—breaks callers using `current_thread` runtimes or `#[tokio::test]`.
- **Doing a single 10-microsecond `HashMap` lookup inside `spawn_blocking`**—thread handoff overhead exceeds the work itself.
- **Assuming `tokio::time::timeout` cancels a `spawn_blocking` task**—the timeout resolves, but the OS thread keeps running until the closure returns.
- **Verification & Budget Mode:** Add a latency/responsiveness test on a `current_thread` runtime where a concurrent ticker task must fire while the offloaded work runs; if the work blocks the worker, the ticker stalls and the test fails. Report checks honestly as `Passed`, `Failed`, or `Not run`.

## References

- [references/blocking-hazards-and-remedies.md](references/blocking-hazards-and-remedies.md) — Catalog of common blocking calls in Rust async code and the exact remedy for each.
- [references/spawn-blocking-and-budgeting.md](references/spawn-blocking-and-budgeting.md) — Tuning `spawn_blocking`, `block_in_place` pitfalls, cooperative budgeting, and `rayon` handoff boundaries.
