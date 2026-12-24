---
name: rust-streams-and-backpressure
description: Use this when working with futures::Stream or tokio_stream in Rust—bounding async concurrency with buffered or buffer_unordered, eliminating unbounded .collect() memory spikes, pinning !Unpin streams safely, and batching/chunking stream pipelines.
---

# Rust Streams and Backpressure

Streams in Rust are **pull-based**: downstream controls the pace by polling `poll_next`. Preserve that backpressure end-to-end by bounding in-flight concurrency, avoiding unbounded `.collect()`, and processing in fixed-size chunks.

## When to Use (and When Not To)

- **Use this skill** when building or reviewing `futures::Stream` / `tokio_stream` pipelines, choosing `buffered` vs `buffer_unordered` vs `for_each_concurrent`, fixing `Stream` pinning compiler errors, or removing memory spikes from `.collect::<Vec<_>>().await`.
- **Do not use this skill** for:
  - Channel selection (`mpsc`, `watch`, `broadcast`) (use `rust-channels-and-backpressure`).
  - Spawning independent tasks with `JoinSet` (use `rust-tokio-runtime-and-tasks`).
  - CPU-bound parallel iterators (use `rust-rayon-data-parallelism`).

## Core Rules

1. **Never call `.collect::<Vec<_>>().await` on an unbounded or large stream.** Process items incrementally via `while let Some(item) = stream.next().await` or bounded batches so memory stays `O(concurrency + batch_size)`.
2. **Cap concurrent futures explicitly.** Use `.buffer_unordered(limit)` (higher throughput when order does not matter) or `.buffered(limit)` (preserves input order, but subject to head-of-line blocking). Avoid `for_each_concurrent(None, ...)`—`None` means **unbounded** concurrency.
3. **Pin `!Unpin` streams on the stack before polling.** Use `tokio::pin!(stream)` or `std::pin::pin!(stream)` (Rust 1.68+) instead of heap-allocating with `Box::pin(stream)` unless you need type erasure (`Pin<Box<dyn Stream>>`) or must move the stream across scopes. See [references/stream-combinators-and-pinning.md](references/stream-combinators-and-pinning.md).
4. **Use `TryStreamExt` for fallible pipelines.** Prefer `try_buffer_unordered(limit)` / `try_for_each` so the first error short-circuits and drops remaining in-flight futures cleanly.
5. **Batch downstream writes with both size and time bounds.** Use `tokio_stream::StreamExt::chunks_timeout(max_items, max_wait)` so partial batches flush promptly during low traffic instead of stalling indefinitely.

## Concrete Before / After Patterns

### Bounded Concurrent Processing Without Unbounded `.collect()`

**Before (buffers entire stream in memory, then runs unbounded fan-out):**
```rust
use futures::future::join_all;
use futures::StreamExt;

async fn process_all(stream: impl futures::Stream<Item = Job>) -> Result<(), Error> {
    let jobs: Vec<Job> = stream.collect().await; // OOM risk on large stream!
    let futs = jobs.into_iter().map(run_job);
    for res in join_all(futs).await {            // Unbounded concurrency!
        res?;
    }
    Ok(())
}
```

**After (pull-based streaming with strict concurrency bound and error short-circuit):**
```rust
use futures::{Stream, StreamExt, TryStreamExt};

async fn process_all(
    stream: impl Stream<Item = Job>,
    max_in_flight: usize,
) -> Result<(), Error> {
    stream
        .map(run_job)
        .buffer_unordered(max_in_flight)
        .try_for_each(|()| async { Ok(()) })
        .await
}
```

### Stack Pinning a `!Unpin` Stream

**Before (fails to compile: `Stream` is `!Unpin` so `.next()` cannot be called directly):**
```rust
use tokio_stream::StreamExt;

async fn consume(mut s: impl futures::Stream<Item = Event>) {
    while let Some(ev) = s.next().await {
        handle(ev).await;
    }
}
```

**After (zero-allocation stack pin with `tokio::pin!`):**
```rust
use tokio_stream::StreamExt;

async fn consume(s: impl futures::Stream<Item = Event>) {
    tokio::pin!(s);
    while let Some(ev) = s.next().await {
        handle(ev).await;
    }
}
```

## Anti-Patterns & Stop Rules

- **Passing `None` to `for_each_concurrent(None, ...)`** on untrusted or large streams—spawns unbounded concurrent futures and exhausts sockets/memory.
- **Using `join_all` over a collected stream** instead of `buffer_unordered(limit)`.
- **Re-creating a stream or forgetting to pin it inside `tokio::select!`**—check cancellation safety of the underlying stream before selecting on `stream.next()`.
- **Using `.chunks(n)` without a timeout** on low-volume live event streams—the last partial batch sits in memory until `n` items arrive or the stream closes.
- **Verification & Budget Mode:** Add a unit test verifying peak concurrency never exceeds `max_in_flight` (e.g. using an `AtomicUsize` in-flight counter) and that errors short-circuit cleanly. Report checks as `Passed`, `Failed`, or `Not run`.

## References

- [references/stream-combinators-and-pinning.md](references/stream-combinators-and-pinning.md) — Comparing `buffered`, `buffer_unordered`, `try_buffer_unordered`, `for_each_concurrent`, and stack vs heap pinning.
- [references/batching-and-memory-bounds.md](references/batching-and-memory-bounds.md) — Memory-bounded streaming, `chunks_timeout`, and handling slow consumers cleanly.
