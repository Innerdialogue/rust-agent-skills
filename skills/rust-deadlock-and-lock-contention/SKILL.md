---
name: rust-deadlock-and-lock-contention
description: Use this when fixing or preventing deadlocks and lock contention in sync or async Rust—avoiding std::sync::Mutex guards held across .await, choosing std::sync::Mutex vs tokio::sync::Mutex or RwLock, enforcing lock ordering, and diagnosing hung tasks.
---

# Rust Deadlock and Lock Contention

Never hold a blocking lock across an `.await` point, and keep every critical section as short as possible. In async Rust, a single misplaced `MutexGuard` can stall an entire worker thread or deadlock the executor.

## When to Use (and When Not To)

- **Use this skill** when encountering `future cannot be sent` caused by `MutexGuard`, diagnosing hung async tasks or high tail latency from lock contention, choosing between `std::sync::Mutex`, `parking_lot::Mutex`, `tokio::sync::Mutex`, `RwLock`, or actor/channel ownership, or fixing lock-order inversions.
- **Do not use this skill** for:
  - Lock-free atomic flags/counters (use `rust-atomics-and-memory-ordering`).
  - Blocking I/O or CPU work starving the executor without locks (use `rust-blocking-in-async`).
  - General bug reproduction before identifying locks as the suspect (use `rust-systematic-debugging`).

## Core Rules

1. **Default to `std::sync::Mutex` (or `parking_lot::Mutex`) for short, in-memory critical sections—never across `.await`.** Lock, read/mutate/clone the small value, drop the guard in a tight block, then `.await`.
2. **Use `tokio::sync::Mutex` only when you genuinely must hold the lock across an `.await`** (e.g. serializing exclusive access to an async I/O resource like a connection). Prefer an actor task + `mpsc` channel when contention or ownership gets complex. See [references/lock-selection-and-patterns.md](references/lock-selection-and-patterns.md).
3. **Never acquire two locks in inconsistent order.** Define a strict global lock hierarchy (e.g. always lock `A` before `B`), or merge coupled state under one lock.
4. **Watch out for `RwLock` deadlocks and writer starvation.** Never attempt to upgrade a read guard to a write guard on the same thread/task, and avoid recursive read locks on the same task when a writer may be waiting (which deadlocks fair/write-preferring `RwLock`s).
5. **Measure contention before micro-optimizing.** Shrink critical sections first (move formatting, hashing, serialization, and I/O outside the lock) before introducing sharded maps (`DashMap`) or lock-free structures.

## Concrete Before / After Patterns

### Dropping `std::sync::MutexGuard` Before `.await`

**Before (holds blocking lock across `.await`; fails `Send` or deadlocks executor):**
```rust
async fn record_and_notify(state: &Mutex<State>, client: &HttpClient) -> Result<(), Error> {
    let mut guard = state.lock().unwrap();
    guard.count += 1;
    let snapshot = guard.count;
    client.post_metric(snapshot).await?; // BUG: lock still held across .await!
    Ok(())
}
```

**After (scoped critical section, zero lock held across `.await`):**
```rust
async fn record_and_notify(state: &Mutex<State>, client: &HttpClient) -> Result<(), Error> {
    let snapshot = {
        let mut guard = state.lock().expect("state mutex poisoned");
        guard.count += 1;
        guard.count
    }; // guard dropped here
    client.post_metric(snapshot).await?;
    Ok(())
}
```

### Fixing Lock-Order Inversion

**Before (Task 1 locks `a` then `b`; Task 2 locks `b` then `a` -> classic AB-BA deadlock):**
```rust
// Task 1
let _g1 = a.lock().unwrap();
let _g2 = b.lock().unwrap();

// Task 2
let _g2 = b.lock().unwrap();
let _g1 = a.lock().unwrap();
```

**After (consistent ordering or combined state under one lock):**
```rust
struct Combined {
    a: Account,
    b: Ledger,
}
// Single mutex eliminates AB-BA ordering bugs entirely:
let mut guard = combined.lock().expect("combined mutex poisoned");
guard.a.debit(amount);
guard.b.record(amount);
```

## Anti-Patterns & Stop Rules

- **Blindly switching `std::sync::Mutex` to `tokio::sync::Mutex` just to silence a `!Send` compiler error**—this hides slow critical sections, adds async overhead, and can still deadlock on re-entrant/cyclic awaits.
- **Calling `try_lock()` in a spin loop** (`loop { if let Ok(g) = m.try_lock() { break g; } }`)—burns 100% CPU and starves the lock holder on single-threaded or loaded runtimes.
- **Holding a `DashMap` `Ref`/`RefMut` shard guard across `.await` or while looking up a second key**—can self-deadlock on hash shard collision.
- **Acquiring a `tokio::sync::RwLock` read lock twice in the same task** while another task waits for a write lock (fairness blocks the second read -> self-deadlock).
- **Verification & Budget Mode:** Add a regression test wrapped in `tokio::time::timeout` (e.g. 2 seconds) so a deadlock fails fast instead of hanging CI. Enable `clippy::await_holding_lock` where Clippy is available. Report checks honestly as `Passed`, `Failed`, or `Not run`.

## References

- [references/lock-selection-and-patterns.md](references/lock-selection-and-patterns.md) — Comparing `std::sync::Mutex`, `parking_lot`, `tokio::sync::Mutex`, `RwLock`, and actors.
- [references/deadlock-diagnosis.md](references/deadlock-diagnosis.md) — Diagnostic checklist for AB-BA deadlocks, `RwLock` self-deadlocks, `DashMap` shard stalls, and async inspection tools.
