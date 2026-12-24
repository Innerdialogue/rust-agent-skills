---
name: rust-channels-and-backpressure
description: Use this when choosing Rust async channels (mpsc, oneshot, broadcast, watch), replacing unbounded channels to prevent OOM growth, implementing backpressure or load shedding, or designing clean sender and receiver drop semantics.
---

# Rust Channels and Backpressure

Every queue in an async system must have an explicit bound and a defined policy when full. Unbounded channels hide slow consumers until memory exhaustion crashes the process.

## When to Use (and When Not To)

- **Use this skill** when selecting between `mpsc`, `oneshot`, `broadcast`, and `watch`, removing `unbounded_channel`, implementing `reserve` / `try_send` backpressure, or debugging hung receivers caused by leaked `Sender` clones.
- **Do not use this skill** for:
  - Stream combinators (`buffer_unordered`, chunking, pinning) (use `rust-streams-and-backpressure`).
  - Process-wide graceful shutdown orchestration (use `rust-graceful-shutdown`).
  - Shared-memory locking and deadlock diagnosis (use `rust-deadlock-and-lock-contention`).

## Core Rules

1. **Match channel type to the communication pattern.** Do not force `mpsc` where `oneshot` (request-reply), `watch` (latest state/config), or `broadcast` (fan-out events) fits directly. See [references/channel-selection-matrix.md](references/channel-selection-matrix.md).
2. **Default to bounded channels.** Always start with `tokio::sync::mpsc::channel(capacity)` instead of `unbounded_channel()`. Treat any unbounded channel as a design smell that requires a written proof of why producers are already externally bounded.
3. **Choose an explicit full-queue policy.** When a bounded channel fills up, decide deliberately between:
   - **Backpressure (`send().await` / `reserve().await`):** slow producers down to match consumers.
   - **Load shedding (`try_send`):** drop or reject new work fast with an error/metric (e.g. HTTP 429/503).
   - **Latest-value overwrite (`watch`):** keep only the newest snapshot.
4. **Prevent hung receivers from leaked `Sender` clones.** `mpsc::Receiver::recv()` only returns `None` once **every** `Sender` (including the original template held by a supervisor or struct) is dropped.
5. **Handle `broadcast` lag explicitly.** `RecvError::Lagged(n)` is not fatal; decide whether the consumer logs and continues, resyncs full state, or disconnects.

## Concrete Before / After Patterns

### Replacing Unbounded Queue with Bounded Backpressure or Load Shedding

**Before (unbounded memory growth under slow consumer):**
```rust
let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel::<Job>();

// Producer can enqueue millions of jobs if consumer stalls
tx.send(job).map_err(|_| AppError::Closed)?;
```

**After (bounded channel with explicit load shedding at the ingress edge):**
```rust
use tokio::sync::mpsc::{self, error::TrySendError};

let (tx, mut rx) = mpsc::channel::<Job>(1024);

match tx.try_send(job) {
    Ok(()) => Ok(()),
    Err(TrySendError::Full(_dropped_job)) => Err(AppError::Overloaded),
    Err(TrySendError::Closed(_)) => Err(AppError::ShuttingDown),
}
```
For internal pipelines where producers should slow down rather than drop work, use `tx.send(job).await` (or `tx.reserve().await` inside `tokio::select!`).

### Avoiding a Leaked `Sender` That Prevents Consumer Exit

**Before (`tx` stays alive in the parent scope, so `rx.recv()` hangs forever):**
```rust
let (tx, mut rx) = mpsc::channel(64);
for item in items {
    let tx = tx.clone();
    tokio::spawn(async move {
        let _ = tx.send(process(item).await).await;
    });
}
// BUG: original `tx` is still in scope!
while let Some(res) = rx.recv().await {
    collect(res);
}
```

**After (drop the original `tx` before draining `rx`):**
```rust
let (tx, mut rx) = mpsc::channel(64);
for item in items {
    let tx = tx.clone();
    tokio::spawn(async move {
        let _ = tx.send(process(item).await).await;
    });
}
drop(tx); // Now `rx.recv()` returns `None` once all workers finish.

while let Some(res) = rx.recv().await {
    collect(res);
}
```

## Anti-Patterns & Stop Rules

- **Using `unbounded_channel()` "just to avoid `.await` on send"**—this trades a compile-time convenience for an unbounded OOM vector.
- **Holding a `MutexGuard` while awaiting `tx.send().await`**—if the consumer needs that same lock, the system deadlocks immediately.
- **Ignoring `SendError` or `RecvError::Lagged` silently** with `let _ = ...` in critical pipelines without metrics or shutdown awareness.
- **Choosing huge arbitrary capacities (e.g. `1_000_000`)** instead of sizing to expected burst depth and memory per item.
- **Verification & Budget Mode:** Test full-queue behaviour (backpressure or `TrySendError::Full`) and clean channel closure with unit tests using small capacities (e.g. `1` or `2`). Report checks as `Passed`, `Failed`, or `Not run`.

## References

- [references/channel-selection-matrix.md](references/channel-selection-matrix.md) — Comparison of `mpsc`, `oneshot`, `broadcast`, `watch`, and multi-consumer alternatives.
- [references/backpressure-and-drop-patterns.md](references/backpressure-and-drop-patterns.md) — Sizing bounded channels, `reserve()` permits, request-reply via `oneshot`, and drop semantics.
