---
name: rust-interior-mutability
description: Choose and use Rust interior mutability correctly - Cell for Copy values, RefCell for runtime-checked borrows on one thread, OnceLock/OnceCell for one-time initialization, Mutex and RwLock for shared mutation across threads, and atomics for simple counters and flags. Use when mutation is needed behind a shared reference, when designing caches, counters, or registries, when RefCell borrow panics (BorrowMutError) or poisoned locks appear, or when a lock guard is held across .await.
---

# Rust Interior Mutability

## Overview

Interior mutability allows changing data through a shared reference (`&T`) by moving the borrow check from compile time to runtime (`RefCell`), by copying values in and out (`Cell`), or by synchronizing access (`Mutex`, `RwLock`, atomics). It is the right tool when a type must present a shared interface but still mutate internal state, such as caches, counters, or lazy initialization.

**Core principle:** use the smallest mechanism that fits: restructure ownership first; then `Cell` for `Copy` data; `RefCell` for single-threaded shared mutation; atomics for simple shared primitives; `Mutex`/`RwLock` for shared data across threads.

## When to Use

- A method takes `&self` but must update internal state (memoization, metrics, lazy fields).
- Choosing between `Cell`, `RefCell`, `OnceLock`, `Mutex`, `RwLock`, and atomics.
- Runtime panics: `already borrowed: BorrowMutError`, `already mutably borrowed: BorrowError`, or poisoned lock errors.
- Async code that holds a lock guard across `.await`, causing futures that are not `Send` or deadlocks.

**When NOT to use:** the code can be restructured to use `&mut self` or split borrows; prefer plain ownership (see `rust-borrow-checker-fixes`).

## Selection Table

| Need | Single-threaded | Multi-threaded |
|---|---|---|
| Mutate a `Copy` value | `Cell<T>` | `Atomic*` (for integers, bool, pointers) |
| Mutate non-`Copy` data | `RefCell<T>` | `Mutex<T>` or `RwLock<T>` |
| Initialize once | `OnceCell<T>` | `OnceLock<T>` |
| Many readers, few writers | `RefCell<T>` (runtime borrow counts) | `RwLock<T>` |
| Simple counter or flag | `Cell<usize>` | `AtomicUsize`, `AtomicBool` |

`Rc<RefCell<T>>` shares single-threaded mutable data; `Arc<Mutex<T>>` shares it across threads. Shared ownership is covered in `rust-smart-pointers-and-cow`.

## Rules

1. **Try ownership restructuring first.** Interior mutability is for designs that need shared access, not for silencing borrow errors.
2. **Keep borrows from `RefCell` short.** End them before calling code that might borrow the same cell again.
3. **Never call unknown code (callbacks, trait methods) while holding a `RefCell` borrow or a lock guard** unless you know it cannot re-enter.
4. **Handle lock poisoning deliberately.** Decide whether to recover (`unwrap_or_else(|e| e.into_inner())`) or propagate; do not `unwrap` in library code without a reason.
5. **Do not hold a `std::sync::MutexGuard` across `.await`.** Drop it before awaiting, or use an async-aware mutex if the guard must live across awaits.
6. **Choose atomic orderings conservatively.** `Ordering::SeqCst` is the safe default; weaker orderings need a clear justification.
7. **Keep interior mutability out of public API types where possible**, or document the runtime borrow rules.
8. **Remember `Cell` and `RefCell` are not `Sync`**, so they cannot be shared between threads.

## Cell

```rust
use std::cell::Cell;

struct Counter { hits: Cell<u32> }

impl Counter {
    fn hit(&self) { self.hits.set(self.hits.get() + 1); }
    fn hits(&self) -> u32 { self.hits.get() }
}
```

`Cell` never hands out references to its contents, so it cannot panic from borrowing. `Cell::take` and `Cell::replace` work for non-`Copy` types by moving values.

## RefCell

```rust
use std::cell::RefCell;
use std::collections::HashMap;

struct Cache { entries: RefCell<HashMap<String, u32>> }

impl Cache {
    fn get_or_compute(&self, key: &str) -> u32 {
        if let Some(v) = self.entries.borrow().get(key) {
            return *v; // immutable borrow ends at the end of this statement
        }
        let value = key.len() as u32;
        self.entries.borrow_mut().insert(key.to_owned(), value);
        value
    }
}
```

A conflicting borrow panics at runtime:

```rust
use std::cell::RefCell;

fn conflict(c: &RefCell<i32>) {
    let a = c.borrow();
    let mut b = c.borrow_mut(); // panics: already borrowed: BorrowMutError
    *b += *a;
}
```

Use `try_borrow` / `try_borrow_mut` if a conflict is possible and should be handled instead of panicking.

## OnceLock

```rust
use std::sync::OnceLock;

static CONFIG: OnceLock<String> = OnceLock::new();

fn config() -> &'static str {
    CONFIG.get_or_init(|| String::from("default"))
}
```

`OnceLock` is for values initialized once and then read. `std::sync::LazyLock` (stable since Rust 1.80) pairs a `OnceLock` with an initializer closure.

## Mutex and RwLock

```rust
use std::sync::{Arc, Mutex};

#[derive(Clone, Default)]
struct Registry { items: Arc<Mutex<Vec<String>>> }

impl Registry {
    fn add(&self, item: String) {
        let mut guard = self.items.lock().unwrap_or_else(|e| e.into_inner());
        guard.push(item);
    }

    fn len(&self) -> usize {
        self.items.lock().unwrap_or_else(|e| e.into_inner()).len()
    }
}
```

Lock poisoning happens when a thread panics while holding the lock. Recovering with `into_inner` is reasonable when the protected data's invariant is preserved or can be restored.

## Atomics

```rust
use std::sync::atomic::{AtomicU64, Ordering};

static REQUESTS: AtomicU64 = AtomicU64::new(0);

fn record_request() -> u64 {
    REQUESTS.fetch_add(1, Ordering::Relaxed) + 1
}
```

`Relaxed` is fine for a counter whose value is not used to synchronize other data. For flags that guard access to other memory, use stronger orderings or a lock.

## Locks across await

```rust
use std::sync::Mutex;

async fn save(data: &Mutex<Vec<u8>>) {
    let snapshot = {
        let guard = data.lock().unwrap_or_else(|e| e.into_inner());
        guard.clone()
    }; // guard dropped here
    write_somewhere(&snapshot).await;
}

async fn write_somewhere(_bytes: &[u8]) {}
```

A `std::sync::MutexGuard` is not `Send` on some platforms and, even where it is, holding it across `.await` can block other tasks or deadlock. Scope the guard so it is dropped before the await.

Details: [references/choosing-interior-mutability.md](references/choosing-interior-mutability.md) and [references/runtime-hazards.md](references/runtime-hazards.md).

## Anti-patterns

- `RefCell` used to bypass a borrow error that ownership restructuring would fix.
- Long-lived `Ref` or `RefMut` borrows stored in structs.
- Calling callbacks while holding a borrow or lock.
- `unwrap()` on `lock()` in library code without considering poisoning.
- Holding standard mutex guards across `.await`.
- Using `Rc<RefCell<T>>` in multi-threaded code (it is not `Send`).
- Relaxed atomics used to publish data between threads.

## Stop Rules

- Stop and ask before introducing shared mutable global state.
- If deadlock or re-entrancy is possible, design the lock ordering or split the data before coding around it.
- If the fix requires an async mutex from a runtime crate, check that the project already uses that runtime.

## Verification Checklist

- [ ] Interior mutability justified; ownership restructuring considered
- [ ] Smallest suitable primitive chosen
- [ ] `RefCell` borrows short; no callbacks while borrowed
- [ ] Poisoning handled deliberately
- [ ] No standard lock guards across `.await`
- [ ] Atomic orderings justified
- [ ] `cargo check --all-targets` and `cargo test` pass, including concurrency tests where relevant

## References

- [references/choosing-interior-mutability.md](references/choosing-interior-mutability.md): decision guide and API notes for Cell, RefCell, OnceCell, OnceLock, Mutex, RwLock, and atomics.
- [references/runtime-hazards.md](references/runtime-hazards.md): RefCell borrow panics, re-entrancy, poisoning, deadlocks, and async lock issues.
