# Choosing Interior Mutability

## Decision flow

1. Can the API take `&mut self` or restructure ownership? If yes, do that.
2. Is the data `Copy` and accessed on one thread? Use `Cell<T>`.
3. Is the data non-`Copy` and accessed on one thread? Use `RefCell<T>`.
4. Is the value initialized once? Use `OnceCell<T>` (single-threaded) or `OnceLock<T>` (thread-safe).
5. Is it a simple integer, bool, or pointer shared across threads? Use an atomic.
6. Otherwise, across threads, use `Mutex<T>`, or `RwLock<T>` when reads dominate and contention is measured.

## API notes

### Cell<T>

- `get` (requires `T: Copy`), `set`, `replace`, `take` (requires `T: Default`), `swap`.
- `get_mut` gives `&mut T` from `&mut Cell<T>` without runtime checks.
- No references into the cell, so no borrow panics.

### RefCell<T>

- `borrow` returns `Ref<T>`; `borrow_mut` returns `RefMut<T>`.
- `try_borrow` and `try_borrow_mut` return `Result` instead of panicking.
- Multiple immutable borrows can coexist; a mutable borrow excludes all others.
- Not `Sync`.

### OnceCell<T> and OnceLock<T>

- `OnceCell` (single-threaded) and `OnceLock` (thread-safe) set a value at most once.
- `get_or_init` initializes on first access.
- `set` returns `Err` if already initialized.
- `LazyLock<T>` wraps `OnceLock<T>` with an initializer and dereferences to `T`.

```rust
use std::sync::LazyLock;

static WORDS: LazyLock<Vec<&'static str>> = LazyLock::new(|| vec!["a", "b"]);

fn count() -> usize { WORDS.len() }
```

### Mutex<T>

- `lock` returns `LockResult<MutexGuard<T>>`; the guard dereferences to `T` and unlocks on drop.
- Poisoning: if a thread panics while holding the lock, later `lock` calls return `Err(PoisonError<MutexGuard<T>>)`.

### RwLock<T>

- `read` allows multiple concurrent readers; `write` gives exclusive access.
- Writer starvation behaviour depends on the platform and standard library implementation; do not rely on fairness.

### Atomics

- Types: `AtomicBool`, `AtomicUsize`, `AtomicI32`, `AtomicPtr<T>`, and others.
- Operations: `load`, `store`, `fetch_add`, `compare_exchange`, `swap`.
- Orderings: `Relaxed`, `Acquire`, `Release`, `AcqRel`, `SeqCst`.

## Thread safety summary

| Type | Send | Sync |
|---|---|---|
| `Cell<T>` | Yes if `T: Send` | No |
| `RefCell<T>` | Yes if `T: Send` | No |
| `Rc<T>` | No | No |
| `Mutex<T>` | Yes if `T: Send` | Yes if `T: Send` |
| `RwLock<T>` | Yes if `T: Send` | Yes if `T: Send + Sync` |
| `Arc<T>` | Yes if `T: Send + Sync` | Yes if `T: Send + Sync` |
