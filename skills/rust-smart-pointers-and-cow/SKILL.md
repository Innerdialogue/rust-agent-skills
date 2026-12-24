---
name: rust-smart-pointers-and-cow
description: Choose Rust smart pointers and copy-on-write types deliberately - Box for heap allocation, recursive types, and trait objects; Rc for single-threaded shared ownership; Arc for thread-safe shared ownership; Weak to break reference cycles; and Cow<'_, str> or Cow<'_, [T]> to borrow when possible and allocate only when needed. Use when deciding how to own or share data, when Rc/Arc misuse causes cycles or leaks, when Rc crosses threads (E0277 cannot be sent between threads safely), or when clones and allocations could be avoided with borrowing.
---

# Rust Smart Pointers and Cow

## Overview

Smart pointers control where data lives and who owns it. `Box<T>` gives single ownership on the heap. `Rc<T>` shares ownership on one thread; `Arc<T>` shares it across threads with atomic reference counting. `Weak<T>` refers to shared data without keeping it alive. `Cow<'a, B>` holds either a borrow or an owned value and clones only when mutation is needed.

**Core principle:** use plain ownership and borrowing by default. Reach for a smart pointer only when the ownership shape requires it: heap indirection, shared ownership, weak references, or conditional allocation.

## When to Use

- Choosing between `Box`, `Rc`, `Arc`, `Weak`, and plain ownership.
- Recursive data structures or large values that should not be moved inline.
- Shared ownership across modules or threads.
- Memory growth caused by reference cycles (`Rc`/`Arc` cycles are never dropped).
- `E0277`: `Rc<T>` cannot be sent between threads safely.
- Functions that usually return borrowed data but sometimes must allocate.

## Selection Table

| Need | Use |
|---|---|
| Single owner, heap allocation, recursive type, trait object | `Box<T>` |
| Shared ownership, one thread | `Rc<T>` |
| Shared ownership, multiple threads | `Arc<T>` |
| Back-reference or cache entry that must not keep data alive | `Weak<T>` |
| Shared mutation on one thread | `Rc<RefCell<T>>` (see `rust-interior-mutability`) |
| Shared mutation across threads | `Arc<Mutex<T>>` or `Arc<RwLock<T>>` |
| Borrow usually, own sometimes | `Cow<'a, str>`, `Cow<'a, [T]>` |

## Rules

1. **Start with owned values and references.** Smart pointers add allocation, indirection, or reference counting.
2. **Use `Box<T>` for recursive types** (`enum List { Cons(T, Box<List<T>>), Nil }`), for large values that move often, and for `Box<dyn Trait>`.
3. **Do not box just to "avoid copies"** of small types; boxing adds a heap allocation.
4. **Use `Rc<T>` only on one thread**; use `Arc<T>` when data crosses threads.
5. **Break cycles with `Weak<T>`**: parents own children with `Rc`/`Arc`, children refer to parents with `Weak`.
6. **Remember `Rc<T>` and `Arc<T>` give shared (immutable) access.** Mutation needs interior mutability or `make_mut` (clone-on-write when the count is greater than one).
7. **Use `Cow` when a function returns its input unchanged most of the time** but must produce a modified owned value sometimes.
8. **Accept `&str` or `&[T]` parameters rather than `Cow`** unless the function stores the value and wants to avoid cloning borrowed input.

## Box

```rust
enum Expr {
    Num(i64),
    Add(Box<Expr>, Box<Expr>),
}

trait Shape { fn area(&self) -> f64; }
struct Circle { r: f64 }
impl Shape for Circle { fn area(&self) -> f64 { std::f64::consts::PI * self.r * self.r } }

fn shapes() -> Vec<Box<dyn Shape>> {
    vec![Box::new(Circle { r: 1.0 })]
}

fn _keep(e: Expr) -> Expr { e }
```

## Rc and Arc

```rust
use std::rc::Rc;
use std::sync::Arc;

fn single_thread() {
    let shared = Rc::new(String::from("config"));
    let other = Rc::clone(&shared); // increments the count; does not clone the String
    assert_eq!(Rc::strong_count(&shared), 2);
    assert_eq!(other, shared);
}

fn multi_thread() {
    let shared = Arc::new(vec![1, 2, 3]);
    let copy = Arc::clone(&shared);
    std::thread::spawn(move || println!("{copy:?}")).join().unwrap();
}
```

Prefer `Rc::clone(&x)` over `x.clone()` to make the cheap reference-count increment visible.

```rust
use std::rc::Rc;
fn assert_send<T: Send>(_: T) {}
// assert_send(Rc::new(1)); // E0277: `Rc<{integer}>` cannot be sent between threads safely
fn _use_arc() { assert_send(std::sync::Arc::new(1)); }
```

## Weak and cycles

```rust
use std::cell::RefCell;
use std::rc::{Rc, Weak};

struct Node {
    value: i32,
    parent: RefCell<Weak<Node>>,
    children: RefCell<Vec<Rc<Node>>>,
}

fn tree() -> (Rc<Node>, Rc<Node>) {
    let root = Rc::new(Node { value: 1, parent: RefCell::new(Weak::new()), children: RefCell::new(vec![]) });
    let leaf = Rc::new(Node { value: 2, parent: RefCell::new(Rc::downgrade(&root)), children: RefCell::new(vec![]) });
    root.children.borrow_mut().push(Rc::clone(&leaf));
    (root, leaf)
}

fn parent_value(node: &Node) -> Option<i32> {
    node.parent.borrow().upgrade().map(|p| p.value)
}
```

`upgrade` returns `Option<Rc<T>>` because the parent may already be dropped.

## Cow

```rust
use std::borrow::Cow;

fn normalize(input: &str) -> Cow<'_, str> {
    if input.contains(' ') {
        Cow::Owned(input.replace(' ', "_"))
    } else {
        Cow::Borrowed(input)
    }
}

fn demo() {
    assert!(matches!(normalize("abc"), Cow::Borrowed(_)));
    assert_eq!(normalize("a b"), "a_b");
}
```

To mutate, call `to_mut()`, which clones into an owned value if the `Cow` is borrowed:

```rust
use std::borrow::Cow;

fn ensure_suffix(mut s: Cow<'_, str>) -> Cow<'_, str> {
    if !s.ends_with('/') {
        s.to_mut().push('/');
    }
    s
}
```

Details: [references/pointer-selection.md](references/pointer-selection.md) and [references/cow-and-cycles.md](references/cow-and-cycles.md).

## Anti-patterns

- `Rc` or `Arc` everywhere "because ownership is hard".
- `Rc<RefCell<T>>` as a default replacement for borrowing.
- Cycles of strong `Rc`/`Arc` references that leak memory.
- Using `Arc` in single-threaded code where `Rc` suffices (minor cost), or `Rc` where data crosses threads (compile error).
- Boxing small values or every trait object unnecessarily.
- Returning `Cow` from APIs where the result is almost always owned, which complicates callers for no gain.
- Cloning the inner data of an `Rc`/`Arc` when cloning the pointer is intended.

## Stop Rules

- Stop and ask before changing public types from owned or borrowed forms to smart pointers; that changes the API.
- If cycles are inherent and `Weak` does not fit, propose an arena with indices.
- If thread-safety requirements are unclear, confirm whether data crosses threads before choosing `Rc` vs `Arc`.

## Verification Checklist

- [ ] Plain ownership or borrowing ruled out before adding smart pointers
- [ ] `Rc` vs `Arc` matches threading requirements
- [ ] Cycles identified and broken with `Weak` or indices
- [ ] `Cow` used only where it avoids allocations in the common case
- [ ] Public API impact reviewed
- [ ] `cargo check --all-targets` and `cargo test` pass

## References

- [references/pointer-selection.md](references/pointer-selection.md): Box, Rc, Arc, Weak, deref behaviour, clone-on-write with make_mut, and thread safety.
- [references/cow-and-cycles.md](references/cow-and-cycles.md): Cow usage patterns, reference cycles, and alternatives.
