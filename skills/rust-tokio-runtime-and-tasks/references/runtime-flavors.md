# Tokio Runtime Flavors & Testing

## `multi_thread` vs `current_thread`

| Aspect | `multi_thread` | `current_thread` |
| --- | --- | --- |
| Worker threads | Defaults to CPU core count (work-stealing) | Single thread (the thread calling `block_on`) |
| Task parallelism | Parallel across cores | Concurrent via cooperative interleaving |
| Use cases | Network services, RPC servers, multi-core workloads | Small CLIs, embedded/constrained environments, unit tests, `LocalSet` |
| `block_in_place` | Supported | **Panics** |

## Manual Runtime Construction (Production Binaries)

Prefer `tokio::runtime::Builder` over `#[tokio::main]` when you need explicit control over worker threads, thread naming, stack size, or graceful shutdown timeouts:

```rust
let rt = tokio::runtime::Builder::new_multi_thread()
    .worker_threads(4)
    .max_blocking_threads(64)
    .thread_name("api-worker")
    .enable_all()
    .build()?;
```

## Deterministic Async Tests

For timeout, retry, or backoff tests, use paused time on `current_thread` so tests never flake or sleep in real wall-clock time:

```rust
#[tokio::test(flavor = "current_thread", start_paused = true)]
async fn retries_after_backoff() {
    // tokio::time::sleep(...) auto-advances when no other task can progress
}
```
