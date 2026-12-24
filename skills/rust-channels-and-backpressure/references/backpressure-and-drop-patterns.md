# Backpressure, Capacity Sizing, and Drop Semantics

## Sizing Bounded Channels

1. Estimate **memory per item** (including heap allocations inside structs).
2. Set capacity to absorb short producer bursts without stalling the consumer (commonly `32`–`1024` for small messages, smaller for large buffers like 64 KB chunks).
3. Test with capacity `1` or `2` in unit tests to exercise full-queue paths deterministically.

## Sender / Receiver Drop Semantics

- **All `Sender`s dropped:** `mpsc::Receiver::recv()` drains any buffered messages first, then returns `None`.
- **`Receiver` dropped (or `rx.close()` called):**
  - Calling `rx.close()` stops new sends while still letting the receiver drain already-queued items.
  - Dropping `rx` immediately drops buffered items and causes subsequent `send()` calls to return `Err(SendError(item))`.
- **Watch out for `Arc` / struct cycles:** If an actor holds a clone of its own `Sender`, the channel will never close automatically—use an explicit shutdown signal or `WeakSender` (if available) / separate stop command.

## Avoiding Deadlocks with Bounded Channels

A cycle of bounded channels (`A -> B -> A`) can deadlock when both channels fill simultaneously and both tasks block on `send().await`. Break cycles by:
- Using `tokio::select!` to read while waiting to write, or
- Replacing the return path with a `oneshot` channel per request.
