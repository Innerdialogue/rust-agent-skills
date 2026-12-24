---
name: rust-async-cancellation-safety
description: Use this when writing or reviewing tokio::select! loops, timeouts, or cancellable async workflows in Rust to prevent silent data loss, partial writes, or broken invariants when an in-flight future is dropped.
---

# Rust Async Cancellation Safety

In Rust, cancelling a future means **dropping it at any `.await` point**. Inside `tokio::select!` or `tokio::time::timeout`, losing branches are dropped immediately—so any state stored only inside that future is discarded.

## When to Use (and When Not To)

- **Use this skill** when using `tokio::select!`, `tokio::time::timeout`, `FutureExt::race`, or abortable tasks, or when diagnosing missing messages, truncated frames, or skipped work in async event loops.
- **Do not use this skill** for:
  - Process-wide shutdown orchestration and draining (use `rust-graceful-shutdown`).
  - Channel choice and backpressure sizing (use `rust-channels-and-backpressure`).
  - General runtime debugging before isolating whether cancellation is the cause (use `rust-systematic-debugging`).

## Core Rules

1. **Audit every branch of `tokio::select!` for cancellation safety.** Before putting a future inside a `select!` loop, verify whether dropping it mid-poll can lose data or leave I/O half-committed. Consult [references/cancellation-safety-table.md](references/cancellation-safety-table.md).
2. **Never recreate a non-cancellation-safe future on every loop iteration.** Move the future outside the loop and pin it with `tokio::pin!`, or replace it with a cancellation-safe primitive.
3. **Move partial state out of the future.** When reading framed data or accumulating bytes, store the buffer outside `select!` (e.g. `read_buf(&mut buf)` instead of `read_exact(&mut buf)` or `lines().next_line()` only where documented safe).
4. **Reserve capacity before committing side effects.** With `mpsc`, use `tx.reserve().await` inside `select!` and call `permit.send(item)` synchronously in the branch body—never drop an in-flight `tx.send(item)` that already owns `item` unless losing `item` is intentional.
5. **Be explicit about branch priority.** `tokio::select!` polls branches in pseudo-random order by default; add `biased;` only when you intentionally want deterministic priority (e.g., always check shutdown before accepting new work) and starvation is acceptable.

## Concrete Before / After Patterns

### Losing Partial Bytes with `read_exact` in `tokio::select!`

**Before (non-cancellation-safe—drops partial read when `tick` fires):**
```rust
async fn read_frames(mut stream: TcpStream, mut tick: Interval) -> io::Result<()> {
    let mut header = [0u8; 4];
    loop {
        tokio::select! {
            res = stream.read_exact(&mut header) => {
                res?;
                handle_header(header);
            }
            _ = tick.tick() => {
                send_heartbeat().await?;
            }
        }
    }
}
```

**After (buffer owned outside `select!`, cancellation-safe `read_buf`):**
```rust
use bytes::{Buf, BytesMut};
use tokio::io::AsyncReadExt;

async fn read_frames(mut stream: TcpStream, mut tick: Interval) -> io::Result<()> {
    let mut buf = BytesMut::with_capacity(4096);
    loop {
        while buf.len() >= 4 {
            let mut header = [0u8; 4];
            header.copy_from_slice(&buf[..4]);
            buf.advance(4);
            handle_header(header);
        }
        tokio::select! {
            res = stream.read_buf(&mut buf) => {
                if res? == 0 {
                    return Ok(());
                }
            }
            _ = tick.tick() => {
                send_heartbeat().await?;
            }
        }
    }
}
```

### Preserving an In-Flight Future Across Iterations with `tokio::pin!`

**Before (restarts `work()` from scratch every time a signal arrives):**
```rust
loop {
    tokio::select! {
        res = do_long_rpc() => return res,
        _ = status_tick.tick() => log_progress(),
    }
}
```

**After (polls the same pinned future across iterations):**
```rust
let rpc = do_long_rpc();
tokio::pin!(rpc);

loop {
    tokio::select! {
        res = &mut rpc => return res,
        _ = status_tick.tick() => log_progress(),
    }
}
```

## Anti-Patterns & Stop Rules

- **Putting `AsyncReadExt::read_exact`, `AsyncWriteExt::write_all`, or `mpsc::Sender::send` directly in a `select!` loop** without preserving ownership or state.
- **Polling an already-completed pinned future again** in a loop—either `return`/`break` when it finishes, guard the branch with `if !done`, or replace it with a fresh future.
- **Using `biased;` carelessly in a loop** where a permanently ready branch starves lower branches.
- **Assuming `Drop` can run async cleanup** when a future is cancelled. `Drop::drop` is synchronous; design explicit shutdown or RAII state rollback.
- **Verification & Budget Mode:** Write a deterministic test (e.g. with `start_paused = true` and a mocked/chunked `AsyncRead`) that triggers the competing branch mid-operation and verifies zero lost data. Report checks honestly as `Passed`, `Failed`, or `Not run`.

## References

- [references/cancellation-safety-table.md](references/cancellation-safety-table.md) — Cancellation safety matrix for common Tokio I/O, channel, sync, and timer futures.
- [references/select-patterns.md](references/select-patterns.md) — Safe `select!` loop patterns: `tokio::pin!`, `reserve()` permits, `biased;`, and guarding completed branches.
