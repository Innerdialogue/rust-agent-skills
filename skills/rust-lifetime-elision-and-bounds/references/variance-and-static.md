# Variance and 'static

## Variance table

Variance describes whether a subtype relationship is preserved, reversed, or ignored when a type is wrapped.

| Type | Variance in `'a` | Variance in `T` |
|---|---|---|
| `&'a T` | covariant | covariant |
| `&'a mut T` | covariant | invariant |
| `Box<T>`, `Vec<T>`, `Option<T>` | - | covariant |
| `fn(T) -> U` | - | contravariant in `T`, covariant in `U` |
| `Cell<T>`, `RefCell<T>`, `UnsafeCell<T>` | - | invariant |
| `*const T` | - | covariant |
| `*mut T` | - | invariant |
| `PhantomData<T>` | - | covariant |
| `PhantomData<fn(T)>` | - | contravariant |
| `PhantomData<fn(T) -> T>`, `PhantomData<*mut T>` | - | invariant |

Lifetimes are covariant: `'long: 'short` means `'long` can be used where `'short` is expected, so a reference that lives longer can be shortened.

## Why invariance bites

```rust
// A mutable reference to a reference is invariant in the inner lifetime.
fn set<'a>(slot: &mut &'a str, value: &'a str) { *slot = value; }
```

Because `&mut T` is invariant in `T`, the compiler cannot shorten the inner lifetime of `slot`. If it could, the function could store a short-lived reference into a slot that the caller expects to hold a longer one. When an error says lifetimes must match exactly, look for `&mut` pointing at a type that contains a lifetime.

## 'static has two meanings

1. **`'static` as a reference lifetime**: `&'static str` refers to data that lives for the whole program (string literals, leaked allocations, statics).
2. **`T: 'static` as a bound**: `T` contains no non-`'static` references. Owned types such as `String`, `Vec<u8>`, and `i32` satisfy `T: 'static` even though values are dropped normally.

```rust
fn assert_static<T: 'static>(_: &T) {}

fn demo() {
    let owned = String::from("ok");
    assert_static(&owned);    // OK: String: 'static

    // let borrowed: &str = &owned;
    // assert_static(&borrowed); // E0597: `borrowed` does not live long enough
    let _ = &owned;
}
```

## Escaping borrows (E0521)

```rust
fn store<T: 'static>(_: T) {}

// fn f(s: &str) { store(s); } // E0521: borrowed data escapes outside of function
```

Typical occurrences: `std::thread::spawn`, task-spawning APIs that require `'static`, and storing values in global containers. Fix by moving owned data into the thread or task:

```rust
fn g(s: &str) {
    let owned = s.to_owned();
    std::thread::spawn(move || println!("{owned}")).join().unwrap();
}
```

Scoped threads (`std::thread::scope`) allow borrowing locals because every scoped thread is joined before the scope ends:

```rust
fn h(data: &[u32]) -> u32 {
    std::thread::scope(|s| {
        let handle = s.spawn(|| data.iter().sum::<u32>());
        handle.join().unwrap()
    })
}
```

## Guidance

- Prefer owned data across thread and task boundaries unless scoping guarantees the borrow.
- Do not use `Box::leak` to manufacture `'static` references in normal application code.
- Do not add `T: 'static` to a public API unless the API really stores or sends the value beyond the call.
