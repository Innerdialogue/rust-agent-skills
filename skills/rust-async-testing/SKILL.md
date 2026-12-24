---
name: rust-async-testing
description: Write fast, deterministic async tests in Rust with Tokio — use #[tokio::test(start_paused = true)] with tokio::time::advance() instead of real wall-clock sleeps, bound tests with timeouts, synchronize concurrent tasks via channels/notifies, and explicitly test future cancellation safety. Use when testing async services, retries, timeouts, background tasks, streams, or tokio::select! loops.
---

# Rust Async Testing

Async tests must be fast and deterministic. Never rely on wall-clock `tokio::time::sleep` races to wait for background tasks or test timeouts — use Tokio's paused virtual clock, explicit synchronization primitives, bounded timeouts, and cancellation tests.

## When to Use (and When Not To)

**Use when:**
- Testing `async fn`, Tokio tasks, timeouts, retry/backoff loops, rate limiters, graceful shutdown, channels, streams, or `tokio::select!` handlers.
- Diagnosing flaky async tests that pass locally and time out or race in CI.

**Do not use when:**
- The logic under test is synchronous — test it in a plain `#[test]` without spinning up an async runtime.
- Testing real wall-clock / OS timer precision (e.g., benchmarking actual kernel timer jitter) — keep those out of unit tests.

## Core Rules

1. **Use virtual time for timers, retries, and timeouts.** Annotate with `#[tokio::test(start_paused = true)]` (requires Tokio's `test-util` feature in `[dev-dependencies]`) and drive time explicitly with `tokio::time::advance(dur).await`.
2. **Never use `sleep` to "wait for a background task to finish".** Synchronize with a `oneshot::channel`, `Notify`, `Barrier`, or channel message receipt instead of guessing a millisecond delay.
3. **Wrap potentially hanging futures in a bounded `tokio::time::timeout`.** A deadlocked channel or missing wakeup should fail cleanly in 1–5 seconds instead of hanging the entire CI job until the runner kills it.
4. **Test cancellation safety explicitly.** Drop in-progress futures at `.await` points (or race them in `tokio::select!`) and assert that no data is lost, duplicated, or left in a corrupted state.
5. **Pick the right runtime flavor deliberately.** `#[tokio::test]` defaults to `current_thread` (fast, deterministic single-thread scheduling). Use `#[tokio::test(flavor = "multi_thread", worker_threads = 2)]` specifically when testing multi-threaded concurrency, `Send` bounds, or blocking/starvation behavior.
6. **Clean up spawned tasks.** Await `JoinHandle`s (or abort/shut them down cleanly) before the test returns so background panics are not silently dropped.

## Before / After

### Bad: real wall-clock sleep — slow and flaky under CI load

```rust
#[tokio::test]
async fn bad_retry_backoff_test() {
    let handle = tokio::spawn(run_with_5s_timeout());
    // Slow (wastes 6 real seconds) and flaky if CI stalls!
    tokio::time::sleep(std::time::Duration::from_secs(6)).await;
    assert!(handle.is_finished());
}
```

### Good: paused Tokio clock — completes in <1 ms and is 100% deterministic

```rust
use std::time::Duration;
use tokio::time;

#[tokio::test(start_paused = true)]
async fn times_out_after_five_seconds() {
    let mut fut = Box::pin(run_with_5s_timeout());

    // Just before deadline: still pending
    tokio::select! {
        _ = &mut fut => panic!("should not finish before 5s"),
        _ = time::sleep(Duration::from_secs(4)) => {}
    }

    // Advance past deadline: completes immediately in virtual time
    time::advance(Duration::from_secs(2)).await;
    let res = fut.await;
    assert!(matches!(res, Err(OpError::TimedOut)));
}
```

### Cargo Setup

```toml
[dev-dependencies]
tokio = { version = "1", features = ["macros", "rt", "rt-multi-thread", "time", "sync", "test-util"] }
```

## Common Anti-Patterns

- **Calling `std::thread::sleep` inside `#[tokio::test]`.** Blocks the executor thread, stalls timers and other tasks, and breaks `start_paused = true`.
- **Ignoring `JoinHandle` results from `tokio::spawn`.** If a spawned task panics and nobody awaits its `JoinHandle`, the test can still report `ok`.
- **Using `tokio::task::yield_now().await` as a synchronization barrier.** `yield_now()` only yields once to the scheduler; it gives zero guarantee that another task has progressed on a multi-threaded runtime.
- **Forgetting that `start_paused = true` auto-advances when all tasks are sleeping.** If you need to assert an intermediate state *before* a timer fires, use `tokio::select!` or synchronize on a `Notify` rather than assuming time stays frozen across `.await`.
- **Testing only the happy path of `tokio::select!`.** Cancelling a non-cancel-safe future (like `AsyncReadExt::read_buf` on a partial frame or an unbuffered write) silently drops buffered bytes unless you test cancellation explicitly.

## Stop Rules

- **Stop and switch to virtual time** whenever a test calls `tokio::time::sleep` with a duration > 10 ms to wait for a timer or timeout.
- **Stop and add a channel/notify** whenever a test uses `sleep` to "give a spawned task time to start".
- **Stop and inspect for blocking calls** if a `current_thread` test hangs unexpectedly — a synchronous lock (`std::sync::Mutex` held across `.await`) or blocking I/O call may be starving the runtime.

## References

- [references/tokio-time-and-determinism.md](references/tokio-time-and-determinism.md) — Virtual time (`start_paused`, `advance`, auto-advance rules), deterministic task handoffs with `Notify`/`oneshot`, and bounded test timeouts.
- [references/cancellation-and-concurrency.md](references/cancellation-and-concurrency.md) — Testing cancellation safety, `tokio::select!` branch races, `JoinHandle` panic propagation, and `current_thread` vs `multi_thread` selection.
