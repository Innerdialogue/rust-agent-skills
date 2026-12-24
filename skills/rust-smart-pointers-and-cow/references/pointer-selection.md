# Pointer Selection

## Box<T>

Use `Box<T>` when:

- A type is recursive and would otherwise have infinite size.
- A large value should live on the heap to keep moves cheap.
- You need a trait object (`Box<dyn Trait>`).
- You need to return an owned unsized value, such as `Box<str>` or `Box<[T]>`.

```rust
fn boxed_slice(v: Vec<u8>) -> Box<[u8]> {
    v.into_boxed_slice()
}
```

`Box<T>` dereferences to `T`, so methods of `T` are available directly.

## Rc<T>

- Single-threaded shared ownership through reference counting.
- Cloning increments the strong count.
- Provides shared access only: `&T`.
- `Rc::get_mut` returns `Some(&mut T)` only if the strong count is one and there are no weak references.
- `Rc::make_mut` clones the inner value if it is shared, giving unique mutable access.

```rust
use std::rc::Rc;

fn append(mut data: Rc<Vec<u8>>, byte: u8) -> Rc<Vec<u8>> {
    Rc::make_mut(&mut data).push(byte);
    data
}
```

## Arc<T>

- Thread-safe shared ownership with atomic reference counting.
- Same API shape as `Rc` (`Arc::clone`, `Arc::make_mut`, `Arc::downgrade`).
- Use when data is shared across threads or tasks.

```rust
use std::sync::Arc;

fn share() {
    let data = Arc::new(vec![1, 2, 3]);
    let handles: Vec<_> = (0..2)
        .map(|_| {
            let data = Arc::clone(&data);
            std::thread::spawn(move || data.iter().sum::<i32>())
        })
        .collect();
    let total: i32 = handles.into_iter().map(|h| h.join().unwrap()).sum();
    assert_eq!(total, 12);
}
```

## Weak<T>

- Created with `Rc::downgrade` or `Arc::downgrade`.
- Does not keep the value alive; `upgrade` returns `None` when no strong references remain.
- Useful for parent pointers, observers, and caches.

## Deref behaviour

All these pointers implement `Deref` to their inner type. Method calls and shared references coerce automatically. Avoid implementing `Deref` on your own types just to inherit methods unless the type is genuinely a smart pointer.

## Costs

| Pointer | Allocation | Cloning cost | Thread-safe |
|---|---|---|---|
| `Box<T>` | One heap allocation | Deep clone of `T` | Yes if `T` is |
| `Rc<T>` | One heap allocation with counts | Count increment | No |
| `Arc<T>` | One heap allocation with atomic counts | Atomic count increment | Yes if `T: Send + Sync` |
