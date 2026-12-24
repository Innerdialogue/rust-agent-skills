# Safe `tokio::select!` Patterns

## 1. Two-Phase Send with `reserve()`

Keep ownership of the message until channel capacity is guaranteed:

```rust
let mut pending: Option<Event> = Some(event);

tokio::select! {
    Ok(permit) = tx.reserve(), if pending.is_some() => {
        if let Some(ev) = pending.take() {
            permit.send(ev);
        }
    }
    _ = shutdown.cancelled() => {
        // pending still holds the unsent Event for logging or flushing!
    }
}
```

## 2. Guarding a Pinned Future After Completion

Never poll a `tokio::pin!`-ed future after it has resolved once (doing so panics on `async fn` futures):

```rust
let work = compute_async();
tokio::pin!(work);
let mut work_done = false;

loop {
    tokio::select! {
        res = &mut work, if !work_done => {
            work_done = true;
            handle(res);
        }
        Some(msg) = rx.recv() => {
            handle_msg(msg);
        }
        else => break,
    }
}
```

## 3. When to Use `biased;`

Use `biased;` when branch order is a semantic requirement:
- Shutdown check first, so a flooded channel cannot delay shutdown indefinitely.
- Drain high-priority control messages before data messages.

Avoid `biased;` when multiple peer streams should be served fairly; the default pseudo-random polling prevents starvation.
