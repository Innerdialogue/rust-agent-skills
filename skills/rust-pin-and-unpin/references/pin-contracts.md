# Pin Contracts

## What Pin guarantees

For `Pin<P>` where `P` dereferences to `T`:

- If `T: Unpin`, the guarantee is effectively nothing extra: the value may be moved.
- If `T: !Unpin`, the value behind the pointer will not move from its address until it is dropped. Code that relies on internal pointers can therefore assume they stay valid.

The guarantee starts when the value is pinned and lasts until the destructor runs.

## Unpin

`Unpin` is an auto trait implemented automatically for types whose fields are all `Unpin`. Types become `!Unpin` when they contain `PhantomPinned` or are compiler-generated futures or generators.

```rust
use std::marker::{PhantomPinned, Unpin};

struct Plain { x: u32 }
struct Marked { x: u32, _pin: PhantomPinned }

fn is_unpin<T: Unpin>() {}

fn demo() {
    is_unpin::<Plain>();
    // is_unpin::<Marked>(); // E0277: `PhantomPinned` cannot be unpinned
    is_unpin::<Box<Marked>>(); // Box is Unpin even if its contents are not
}
```

`Box<T>`, `Rc<T>`, and `Arc<T>` are `Unpin` regardless of `T`, because moving the pointer does not move the heap allocation.

## Creating pins

| Method | Safety |
|---|---|
| `Pin::new(p)` | Safe, requires `P::Target: Unpin` |
| `Box::pin(v)` | Safe |
| `std::pin::pin!(v)` | Safe, stack pinning |
| `Pin::new_unchecked(p)` | Unsafe: caller must guarantee the pinning contract |

## Getting references out

| Method | Result | Requirement |
|---|---|---|
| `Pin::get_ref` | `&T` | Always safe |
| `Pin::get_mut` | `&mut T` | `T: Unpin` |
| `Pin::into_inner` | `P` | `P::Target: Unpin` |
| `Pin::get_unchecked_mut` | `&mut T` | Unsafe: must not move the value |

## Structural pinning

A field is **structurally pinned** if pinning the container pins the field. Rules for safe code that projects pins:

- If a field is structurally pinned, you may return `Pin<&mut Field>` from `Pin<&mut Container>`.
- If a field is not structurally pinned, you may return `&mut Field`, but then the container must not rely on that field staying in place, and the container must not be `!Unpin` because of that field.

Drop implementations matter: if the container implements `Drop`, the drop code can observe fields, so moving out of structurally pinned fields is unsound.

Prefer not to write projections by hand. If the project already uses a pin-projection crate, follow its documented approach.

## Checklist for unsafe pinning code

- [ ] The value is not moved after pinning until dropped
- [ ] Drop glue cannot observe moved-out pinned fields
- [ ] Structural pinning choices are documented
- [ ] No `Unpin` impl added for types that must not move
