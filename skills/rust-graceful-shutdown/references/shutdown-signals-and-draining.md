# Shutdown Signal & Draining Patterns

## Choosing a Shutdown Signal Primitive

| Primitive | Best For | Key Behaviour |
| --- | --- | --- |
| `tokio_util::sync::CancellationToken` | Hierarchical services, parent/child scopes | Idempotent `cancel()`, `cancelled()` resolves immediately even if called after cancellation; supports `.child_token()`. |
| `tokio::sync::watch::channel(false)` | Zero-extra-crate shutdown flag | Check `*rx.borrow()` before waiting on `rx.changed().await`; never misses a signal sent before the waiter starts. |
| `tokio::sync::broadcast::channel(1)` | Only when all receivers are subscribed before signal | Risky if a late-starting task subscribes *after* `send()` and hangs forever—prefer `CancellationToken` or `watch`. |

## Draining with `TaskTracker` vs `JoinSet`

- **`JoinSet`:** Best when a single supervisor spawns all tasks and wants their return values/errors. Dropping `JoinSet` aborts remaining tasks.
- **`tokio_util::task::TaskTracker`:** Best when tasks are spawned dynamically from request handlers (e.g. a server accept loop). Call `tracker.close()` then `tracker.wait().await` inside a `tokio::time::timeout`.

## Two-Phase Graceful Drain

1. **Phase 1 (Graceful):** Cancel `ingress_token` -> stop accepting new requests; existing handlers finish in-flight work.
2. **Phase 2 (Forced):** After grace deadline expires, cancel `hard_stop_token` and call `tasks.abort_all()`.
