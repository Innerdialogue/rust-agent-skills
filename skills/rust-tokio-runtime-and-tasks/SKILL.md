---
name: rust-tokio-runtime-and-tasks
description: Use this when spawning and supervising Tokio tasks, replacing detached tokio::spawn calls with JoinSet or structured concurrency, resolving Send + 'static task bounds, or choosing between current_thread and multi_thread Tokio runtimes.
---

# Rust Tokio Runtime and Tasks

Treat every spawned task as an owned resource with a clear supervisor, lifetime, and error path. Detached tasks hide panics, leak memory, and outlive the scope that created them.

## When to Use (and When Not To)

- **Use this skill** when structuring `tokio::spawn`, `JoinSet`, `tokio::try_join!`, `LocalSet`, or configuring `current_thread` vs `multi_thread` Tokio runtimes and test harnesses.
- **Do not use this skill** for:
  - Deciding whether to use async at all (use `rust-async-architecture`).
  - `tokio::select!` cancellation hazards (use `rust-async-cancellation-safety`).
  - Process-wide `SIGTERM` / `ctrl_c` draining (use `rust-graceful-shutdown`).
  - Offloading CPU/sync blocking code (use `rust-blocking-in-async`).

## Core Rules

1. **Prefer structured concurrency over detached `tokio::spawn`.**
   - For a fixed set of concurrent futures, use `tokio::join!` or `tokio::try_join!` (no `'static` or `Send` requirement, automatic cancellation on error).
   - For a dynamic set of tasks, track them in a `tokio::task::JoinSet` (or `tokio_util::task::TaskTracker`) so dropping or cancelling the owner cleans up children.
2. **Always inspect `JoinHandle` results.** Dropping a `JoinHandle` detaches the task; it does **not** cancel it, and any panic or `Err` inside the task is silently lost.
3. **Satisfy `Send + 'static` cleanly.** Move owned data (`String`, `Vec<T>`, `Arc<T>`) into spawned tasks rather than fighting borrow lifetimes. Only use `LocalSet` + `spawn_local` when you genuinely own `!Send` futures (e.g. `Rc`, thread-bound FFI).
4. **Pick the right runtime flavor intentionally.** Use `multi_thread` for multi-core servers; use `current_thread` for lightweight CLIs, deterministic tests (`start_paused = true`), or single-threaded event loops. See [references/runtime-flavors.md](references/runtime-flavors.md).
5. **Bound task fan-out.** Never spawn an unbounded number of tasks per request or input item; cap concurrency with a `Semaphore`, bounded `JoinSet`, or stream combinator.

## Concrete Before / After Patterns

### Replacing Detached Fire-and-Forget Tasks with `JoinSet`

**Before (orphaned tasks, swallowed panics and errors):**
```rust
async fn fetch_all(urls: Vec<String>) {
    for url in urls {
        tokio::spawn(async move {
            let _ = fetch_one(&url).await;
        });
    }
    // Returns immediately while tasks are still running!
}
```

**After (structured supervision with `JoinSet` and bounded concurrency):**
```rust
use tokio::task::JoinSet;

async fn fetch_all(urls: Vec<String>, max_in_flight: usize) -> Result<Vec<Payload>, AppError> {
    let mut set = JoinSet::new();
    let mut iter = urls.into_iter();
    let mut results = Vec::new();

    for url in iter.by_ref().take(max_in_flight) {
        set.spawn(async move { fetch_one(&url).await });
    }

    while let Some(joined) = set.join_next().await {
        let payload = joined.map_err(AppError::TaskJoin)??;
        results.push(payload);
        if let Some(next_url) = iter.next() {
            set.spawn(async move { fetch_one(&next_url).await });
        }
    }
    Ok(results)
}
```
If `fetch_all` returns early on error or is dropped, `JoinSet::drop` aborts all remaining child tasks automatically.

### Avoiding Unnecessary `tokio::spawn` When `try_join!` Fits

**Before (forced cloning to satisfy `'static`):**
```rust
async fn load_profile(db: &Db, user_id: &str) -> Result<(User, Settings), Error> {
    let db1 = db.clone();
    let u1 = user_id.to_owned();
    let db2 = db.clone();
    let u2 = user_id.to_owned();
    let h1 = tokio::spawn(async move { db1.user(&u1).await });
    let h2 = tokio::spawn(async move { db2.settings(&u2).await });
    Ok((h1.await??, h2.await??))
}
```

**After (borrows directly with `tokio::try_join!`):**
```rust
async fn load_profile(db: &Db, user_id: &str) -> Result<(User, Settings), Error> {
    tokio::try_join!(db.user(user_id), db.settings(user_id))
}
```

## Anti-Patterns & Stop Rules

- **Dropping `JoinHandle` thinking it cancels the task.** It detaches the task. Call `handle.abort()` or own it in a `JoinSet`.
- **Using `#[tokio::main]` with default `multi_thread` in tiny tests** when `#[tokio::test(flavor = "current_thread", start_paused = true)]` makes time-dependent tests instant and deterministic.
- **Holding a `!Send` type (like `Rc<T>` or `std::sync::MutexGuard`) across `.await`** inside a spawned future and trying to hack around it with `unsafe impl Send`.
- **Spawning a task per item on an unbounded input list** without a concurrency cap.
- **Verification & Budget Mode:** Run targeted `cargo test -p <crate>` for task supervision and cancellation tests before broader suite runs. Report every check honestly as `Passed`, `Failed`, or `Not run`.

## References

- [references/task-spawning-and-joinset.md](references/task-spawning-and-joinset.md) — Choosing between `join!`, `try_join!`, `tokio::spawn`, `JoinSet`, and `LocalSet`, plus panic/abort handling.
- [references/runtime-flavors.md](references/runtime-flavors.md) — `current_thread` vs `multi_thread` runtimes, manual `Builder` configuration, and deterministic async testing.
