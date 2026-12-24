# Stream Combinators & Pinning Guide

## Concurrency Combinators

| Combinator | Preserves Order? | Concurrency Limit | Error Handling |
| --- | --- | --- | --- |
| `.buffered(n)` | **Yes** | At most `n` futures polled | Yields `Result` items; head-of-line blocks on slow item #1 |
| `.buffer_unordered(n)` | **No** | At most `n` futures polled | Yields items as soon as each completes (best throughput) |
| `.try_buffered(n)` / `.try_buffer_unordered(n)` | Yes / No | At most `n` futures polled | Stops yielding on first `Err`; cancels/drops pending futures when stream drops |
| `.for_each_concurrent(Some(n), f)` | No | At most `n` | Pass `Some(n)`, **never `None`** on unbounded inputs |

## Pinning Streams Cleanly

Why `.next().await` requires `Unpin`: `StreamExt::next(&mut self)` takes `&mut self` where `Self: Unpin`. Streams produced by `async_stream::stream!`, `futures::stream::unfold`, or combinators wrapping `async` blocks are `!Unpin`.

- **Default:** `tokio::pin!(stream)` or `std::pin::pin!(stream)` (Rust 1.68+) — zero heap allocation, works inside any `async fn`.
- **When to use `Box::pin(stream)`:** returning a stream from a trait/function as `Pin<Box<dyn Stream<Item = T> + Send>>`, storing a stream inside a struct field, or moving it after pinning.
