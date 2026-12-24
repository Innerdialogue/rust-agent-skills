# Async Channel Selection Matrix

| Channel | Pattern | Bounded? | Slow Consumer Behaviour | Typical Use Case |
| --- | --- | --- | --- | --- |
| `tokio::sync::mpsc` | Multi-producer, single-consumer | Yes (`channel(n)`) | Producer awaits capacity or `try_send` returns `Full` | Actor mailbox, worker ingestion queue |
| `tokio::sync::oneshot` | Single-producer, single-consumer (1 value) | Always 1 | N/A | Request-reply inside an actor message, bridging `rayon`/`spawn_blocking` |
| `tokio::sync::broadcast` | Multi-producer, multi-consumer (fan-out) | Yes (ring buffer) | Slow receiver gets `RecvError::Lagged(n)` | Pub/sub events where every subscriber wants recent events |
| `tokio::sync::watch` | Single-producer (or cloned sender), multi-consumer | Always 1 (latest) | Intermediate values overwritten; receivers see latest | Live config reloads, health/readiness state, shutdown flag |
| `async-channel` / `flume` | Multi-producer, multi-consumer (work queue) | Yes (`bounded(n)`) | Competing consumers pull items; producers await | Worker pool where N tasks pull from one shared queue |

## Actor Request-Reply Pattern

Combine bounded `mpsc` with an embedded `oneshot::Sender`:

```rust
enum Command {
    Get { key: String, reply: tokio::sync::oneshot::Sender<Option<String>> },
}
```

If the caller times out and drops its `oneshot::Receiver`, `reply.send(...)` returns `Err(val)` cleanly without panicking the actor.
