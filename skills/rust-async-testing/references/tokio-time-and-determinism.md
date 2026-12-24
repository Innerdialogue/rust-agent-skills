# Tokio Virtual Time and Deterministic Synchronization

## How `start_paused = true` Works

1. Time starts frozen at an arbitrary `tokio::time::Instant`.
2. `tokio::time::advance(dur).await` moves the virtual clock forward by `dur` and yields so woken timers can run.
3. **Auto-advance:** When *every* task on the `current_thread` runtime is blocked waiting solely on Tokio timers (no ready tasks, no pending real I/O), Tokio automatically jumps the clock to the next timer deadline.
   - Note: `start_paused = true` requires the `current_thread` runtime (the default for `#[tokio::test]`). It is not supported on `multi_thread`.

## Synchronizing Without `sleep`

Replace "sleep 50ms and hope the server is listening" with explicit handshakes:

```rust
use tokio::sync::oneshot;

#[tokio::test]
async fn server_handles_request_after_ready_signal() {
    let (ready_tx, ready_rx) = oneshot::channel();

    let server = tokio::spawn(async move {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        ready_tx.send(addr).unwrap();
        serve_one(listener).await
    });

    let addr = tokio::time::timeout(std::time::Duration::from_secs(2), ready_rx)
        .await
        .expect("server failed to bind in time")
        .expect("server dropped ready channel");

    let resp = send_request(addr).await.unwrap();
    assert_eq!(resp, "pong");

    server.await.unwrap().unwrap();
}
```

## Bounding Potentially Hanging Tests

Wrap top-level waits on real I/O or multi-task protocols in a timeout helper so deadlocks fail fast with a clear message:

```rust
async fn within<F: std::future::Future>(fut: F) -> F::Output {
    tokio::time::timeout(std::time::Duration::from_secs(5), fut)
        .await
        .expect("async operation timed out (possible deadlock)")
}
```
