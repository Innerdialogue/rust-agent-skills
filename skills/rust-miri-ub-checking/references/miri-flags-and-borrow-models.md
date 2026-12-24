# Miri Flags and Borrow Models

## High-Signal `MIRIFLAGS` Reference

| Flag | What it checks / changes | When to use |
|---|---|---|
| `-Zmiri-strict-provenance` | Rejects integer-to-pointer casts (`usize as *const T`) | Always on new `unsafe` code |
| `-Zmiri-symbolic-alignment-check` | Enforces exact alignment instead of accidental runtime alignment | Always on custom allocators, byte buffers, packed structs |
| `-Zmiri-tree-borrows` | Uses Tree Borrows instead of Stacked Borrows | Diagnosing two-phase / raw-pointer aliasing patterns |
| `-Zmiri-preemption-rate=0.5` | Forces frequent thread switches to surface data races | Concurrent / atomic tests |
| `-Zmiri-disable-isolation` | Allows host filesystem/env/clock access | Only when a test legitimately needs host OS resources (never to hide UB) |
| `-Zmiri-ignore-leaks` | Disables leak detection | Only when intentionally leaking global singletons (`Box::leak`); prefer fixing leaks |
| `-Zmiri-seed=<n>` | Fixes Miri's RNG seed for deterministic replay | Reproducing a flaky concurrency or hash-order failure |

## Stacked Borrows vs Tree Borrows

- **Stacked Borrows (default):** stricter; reborrowing `&mut` pops sibling tags from the borrow stack immediately. Code that passes Stacked Borrows is widely accepted as sound.
- **Tree Borrows (`-Zmiri-tree-borrows`):** more permissive for certain patterns (e.g., creating a raw pointer from `&mut` before reading through another pointer, two-phase borrows), while still catching true aliasing violations.
- **Rule of thumb:** Aim to pass **both** Stacked Borrows and Tree Borrows. If you rely on Tree Borrows semantics, document the exact aliasing invariant in a `// SAFETY:` comment.

## Scaling Heavy Tests for Miri

Miri runs roughly 50x–500x slower than native execution. Keep test coverage without timing out CI by scaling loop counts:

```rust
#[test]
fn stress_ring_buffer() {
    let iters = if cfg!(miri) { 64 } else { 50_000 };
    let mut buf = RingBuffer::with_capacity(8);
    for i in 0..iters {
        buf.push(i);
        assert_eq!(buf.pop(), Some(i));
    }
}
```
