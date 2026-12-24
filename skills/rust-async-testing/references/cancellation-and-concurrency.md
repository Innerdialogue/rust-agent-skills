# Testing Cancellation Safety and Concurrency

## Testing Future Cancellation

In Rust, cancelling an async operation means dropping its `Future` while it is suspended at an `.await`. Test this directly by polling or racing the future, dropping it, and verifying invariants still hold:

```rust
use tokio::sync::mpsc;

#[tokio::test]
async fn queue_consumer_does_not_lose_message_on_cancel() {
    let (tx, mut rx) = mpsc::channel(4);

    // Start waiting for a message, then cancel immediately before any message arrives
    {
        let recv_fut = rx.recv();
        tokio::pin!(recv_fut);
        tokio::select! {
            biased;
            _ = std::future::ready(()) => {} // cancel branch wins
            _ = &mut recv_fut => panic!("no message was sent"),
        }
    }

    // Send after cancellation: message must still be delivered to the next recv
    tx.send("job-1").await.unwrap();
    assert_eq!(rx.recv().await, Some("job-1"));
}
```

## Ensuring Spawned Task Panics Fail the Test

Always await `JoinHandle`s or collect them in a `tokio::task::JoinSet`:

```rust
let mut set = tokio::task::JoinSet::new();
for i in 0..4 {
    set.spawn(async move { process_item(i).await });
}
while let Some(res) = set.join_next().await {
    res.expect("worker task panicked").expect("worker returned Err");
}
```

## Choosing `current_thread` vs `multi_thread`

| Flavor | Use for | Watch out for |
|---|---|---|
| `#[tokio::test]` (`current_thread`) | Virtual time (`start_paused = true`), fast deterministic unit tests | Cannot test true parallel data races across OS threads |
| `#[tokio::test(flavor = "multi_thread", worker_threads = 2)]` | Concurrent lock contention, `Send`/parallelism checks, real blocking-pool tests | Does not support `time::pause()`; must synchronize via channels/barriers |
