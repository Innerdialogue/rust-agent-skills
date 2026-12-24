# Batching & Memory Bounds in Async Streams

## Bounded Batching for Database / Network Sinks

When writing to bulk sinks (PostgreSQL `COPY`, ClickHouse, S3 multipart, Kafka), batching improves throughput dramatically, but pure size-based `.chunks(N)` stalls when traffic trickles.

Prefer `tokio_stream::StreamExt::chunks_timeout(max_size, max_delay)`:
- Flushes as soon as `max_size` items accumulate **or** `max_delay` elapses since the first item in the batch arrived.
- Bounds both peak memory (`max_size * item_size`) and tail latency (`max_delay`).

## Peak-Concurrency Verification Pattern

In tests, verify your concurrency cap deterministically with an `AtomicUsize`:

```rust
let active = Arc::new(AtomicUsize::new(0));
let peak = Arc::new(AtomicUsize::new(0));
// Inside each stream future:
let cur = active.fetch_add(1, Ordering::SeqCst) + 1;
peak.fetch_max(cur, Ordering::SeqCst);
tokio::time::sleep(Duration::from_millis(5)).await;
active.fetch_sub(1, Ordering::SeqCst);
// Assert peak.load(Ordering::SeqCst) <= max_in_flight
```
