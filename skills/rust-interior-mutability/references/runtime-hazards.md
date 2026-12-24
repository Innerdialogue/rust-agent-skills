# Runtime Hazards of Interior Mutability

## RefCell borrow panics

```rust
use std::cell::RefCell;

fn bad(c: &RefCell<Vec<i32>>) {
    let r = c.borrow();
    c.borrow_mut().push(r.len() as i32); // panics: already borrowed: BorrowMutError
}
```

Fixes:

- End the first borrow before the second: copy out the needed value first.

```rust
use std::cell::RefCell;

fn good(c: &RefCell<Vec<i32>>) {
    let len = c.borrow().len() as i32;
    c.borrow_mut().push(len);
}
```

- Use `try_borrow_mut` and handle the conflict if it is legitimate.

## Re-entrancy

```rust
use std::cell::RefCell;

struct Bus { listeners: RefCell<Vec<Box<dyn Fn(&Bus)>>> }

impl Bus {
    fn emit(&self) {
        // Holding the borrow while calling listeners panics if a listener borrows the same cell.
        for listener in self.listeners.borrow().iter() {
            listener(self);
        }
    }
}
```

Fix: clone or snapshot what you need, drop the borrow, then call out. For callbacks stored as `Rc`, cloning the list of callbacks is cheap.

## Poisoning

```rust
use std::sync::{Mutex, MutexGuard};

fn lock_recover<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|poisoned| poisoned.into_inner())
}
```

Recover only if the data is still valid or you restore its invariant. Otherwise propagate an error.

## Deadlocks

- Locking the same non-reentrant `Mutex` twice on one thread deadlocks.
- Locking two mutexes in different orders on different threads can deadlock. Define and follow a lock order.
- Holding a lock while waiting for another thread that needs the same lock deadlocks.

## Locks and async

```rust
use std::sync::Mutex;

async fn update(m: &Mutex<u32>) {
    {
        let mut g = m.lock().unwrap_or_else(|e| e.into_inner());
        *g += 1;
    } // guard dropped before await
    async {}.await;
}
```

Problems with holding a standard guard across `.await`:

- The future may become non-`Send`, so it cannot be spawned on a multi-threaded runtime.
- Other tasks on the same thread can be blocked while waiting for the lock.
- Deadlocks become harder to reason about when tasks are interleaved.

If a guard must be held across an await, use the async runtime's mutex type, which is designed for that, but prefer restructuring so the guard is dropped first.

## Testing

- Add tests that exercise re-entrant callbacks and concurrent access.
- Run tests repeatedly for concurrency issues; consider tools such as loom only if already used in the project.
