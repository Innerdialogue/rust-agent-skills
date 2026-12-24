---
name: rust-atomics-and-memory-ordering
description: Use this when writing or reviewing lock-free Rust atomics (AtomicBool, AtomicUsize, AtomicU64), choosing Relaxed, Acquire, Release, AcqRel, or SeqCst memory orderings, implementing compare_exchange / fetch_update CAS loops, or deciding when a Mutex is simpler and safer.
---

# Rust Atomics and Memory Ordering

Use atomics only for simple, single-word state (counters, flags, state tags, publication pointers) where lock-free access is genuinely needed. Whenever invariants span multiple fields or need waiting/blocking, a `Mutex` is simpler, safer, and often just as fast.

## When to Use (and When Not To)

- **Use this skill** when choosing `Ordering` (`Relaxed`, `Acquire`, `Release`, `AcqRel`, `SeqCst`) for `std::sync::atomic::*`, writing `compare_exchange` / `fetch_update` loops, auditing lock-free flags or metrics counters, or replacing brittle atomics with a `Mutex`.
- **Do not use this skill** for:
  - `Mutex` / `RwLock` deadlocks and async lock contention (use `rust-deadlock-and-lock-contention`).
  - Channel-based coordination (use `rust-channels-and-backpressure`).
  - General `unsafe` debugging or Miri setup across non-atomic UB (use `rust-systematic-debugging`).

## Core Rules

1. **Default to a `Mutex` when invariants span >1 variable.** Two separate atomics do **not** update atomically together. If correctness depends on coordinating two fields, put them in one struct behind a `Mutex`.
2. **Choose the weakest *sound* ordering and document the happens-before pair:**
   - **`Relaxed`:** Purely independent counters/metrics or stop flags that do **not** guard access to any other memory.
   - **`Release` (store) + `Acquire` (load):** Publishing data written before the store so any thread observing the `Acquire` load is guaranteed to see all prior writes.
   - **`AcqRel`:** Read-modify-write ops (`fetch_add`, `swap`, `compare_exchange`) that both consume previously published state and publish new state.
   - **`SeqCst`:** Only when you need a single global total order across **multiple** atomic variables (rare; e.g. Dekker/Peterson-style mutual flags). See [references/memory-ordering-cheat-sheet.md](references/memory-ordering-cheat-sheet.md).
3. **Use `fetch_update` or `compare_exchange_weak` in CAS loops.** Prefer `fetch_update` when transforming a value cleanly; use `compare_exchange_weak` inside loops (cheaper on LL/SC architectures like ARM) and `compare_exchange` for one-shot transitions.
4. **Never write separate `load` + `store` for read-modify-write logic.** `let v = x.load(...); x.store(v + 1, ...)` is a classic lost-update race; use `fetch_add` or a CAS loop.
5. **Respect platform target widths.** `AtomicU64` / `AtomicI64` are not available on all 32-bit targets (`#[cfg(target_has_atomic = "64")]`); use `AtomicUsize` where pointer-width suffices.

## Concrete Before / After Patterns

### Fixing a Lost-Update Race & Wrong Ordering on a Capped Counter

**Before (non-atomic read-modify-write race—multiple threads can exceed `max`):**
```rust
use std::sync::atomic::{AtomicUsize, Ordering};

fn try_reserve(in_flight: &AtomicUsize, max: usize) -> bool {
    let cur = in_flight.load(Ordering::Relaxed);
    if cur >= max {
        return false;
    }
    in_flight.store(cur + 1, Ordering::Relaxed); // RACE: another thread may have incremented!
    true
}
```

**After (atomic CAS via `fetch_update` with explicit orderings):**
```rust
use std::sync::atomic::{AtomicUsize, Ordering};

fn try_reserve(in_flight: &AtomicUsize, max: usize) -> bool {
    in_flight
        .fetch_update(Ordering::AcqRel, Ordering::Acquire, |cur| {
            (cur < max).then_some(cur + 1)
        })
        .is_ok()
}
```

### Publishing Data Safely with `Release` / `Acquire`

**Before (`Relaxed` allows the reader to observe `READY == true` before seeing the written data):**
```rust
// Writer
// data written ...
READY.store(true, Ordering::Relaxed); // BUG: no happens-before guarantee!

// Reader
if READY.load(Ordering::Relaxed) {
    // Reading data here is a data race / stale read!
}
```

**After (`Release` store pairs with `Acquire` load to establish happens-before):**
```rust
// Writer
// data written ...
READY.store(true, Ordering::Release);

// Reader
if READY.load(Ordering::Acquire) {
    // Guaranteed to observe all writes made before the Release store.
}
```
*(In safe Rust, prefer `std::sync::OnceLock` / `OnceCell` over hand-rolled `READY` + `unsafe` publication whenever initializing once.)*

## Anti-Patterns & Stop Rules

- **Slapping `Ordering::SeqCst` everywhere "just to be safe"** without understanding the synchronization protocol—`SeqCst` does not fix broken multi-variable invariants or lost-update load/store races.
- **Using `Relaxed` for a readiness flag that guards non-atomic memory**—reordering on ARM/RISC-V causes real data corruption even when x86-64 hides it.
- **Busy-spinning on an atomic in a tight loop without `std::hint::spin_loop()`** (or worse, spinning inside an async task where it starves the executor)—use `Notify`, `Condvar`, or a channel to wait instead of spinning.
- **Hand-rolling lock-free data structures with `AtomicPtr`** when a `Mutex` or battle-tested crate (`crossbeam`, `arc-swap`) solves the problem safely.
- **Verification & Budget Mode:** Test concurrent atomic logic under stress tests (`cargo test -p <crate>`), and note whether `loom` or `miri` (`cargo +nightly miri test`) were `Passed`, `Failed`, or `Not run`—never claim lock-free soundness from a single-threaded test alone.

## References

- [references/memory-ordering-cheat-sheet.md](references/memory-ordering-cheat-sheet.md) — Exact semantics of `Relaxed`, `Acquire`, `Release`, `AcqRel`, and `SeqCst`, plus happens-before rules.
- [references/cas-loops-and-mutex-boundary.md](references/cas-loops-and-mutex-boundary.md) — `compare_exchange` vs `compare_exchange_weak` vs `fetch_update`, ABA hazards, and when to choose a `Mutex`.
