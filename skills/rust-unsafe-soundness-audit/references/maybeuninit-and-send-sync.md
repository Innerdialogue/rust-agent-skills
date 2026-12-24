# MaybeUninit, Drop Safety, and Send/Sync

## MaybeUninit rules

`MaybeUninit<T>` is a `T`-sized, `T`-aligned slot that may hold uninitialized bytes. It has no drop glue, so values written into it are **not** dropped automatically.

| Operation | Requirement |
| --- | --- |
| `MaybeUninit::uninit()` | Always fine. |
| `slot.write(v)` | Always fine; returns `&mut T`. Does not drop previous contents — if the slot held an initialized value that needs dropping, drop it first. |
| `ptr::write(p, v)` | `p` valid for writes and aligned; does not drop previous contents. |
| `slot.assume_init()` | Slot fully initialized with a valid `T`; moves it out, so the slot must not be read or dropped again as `T`. |
| `slot.assume_init_ref()` / `assume_init_mut()` | Slot initialized with a valid `T`. |
| `slot.assume_init_drop()` | Slot initialized; drops it in place exactly once. |
| `MaybeUninit::zeroed()` then `assume_init` | Only if all-zero is a valid `T`. |

### Arrays

```rust
use std::mem::MaybeUninit;

fn fill_first() {
    // Each element is explicitly MaybeUninit; no assumption about contents.
    let mut buf: [MaybeUninit<u8>; 16] = [const { MaybeUninit::uninit() }; 16];
    buf[0].write(7);
}
```

Never build such arrays with `mem::uninitialized()` or `mem::zeroed()` followed by `assume_init` into `[T; N]`: that claims the array holds initialized `T` values, which is UB unless every bit pattern is valid for `T`.


Convert a fully initialized array with `MaybeUninit::array_assume_init` (stable since 1.84) or `.map(|x| x.assume_init())`.

### Tracking initialization

Keep an explicit count or bitset of initialized elements, and tie it to a drop guard:

```rust
use std::mem::MaybeUninit;

pub struct PartialVec<T> {
    slots: Vec<MaybeUninit<T>>,
    init: usize,
}

impl<T> PartialVec<T> {
    pub fn push(&mut self, v: T) {
        assert!(self.init < self.slots.len());
        self.slots[self.init].write(v);
        self.init += 1; // only after the write succeeded
    }
}

impl<T> Drop for PartialVec<T> {
    fn drop(&mut self) {
        for slot in &mut self.slots[..self.init] {
            // SAFETY: slots[..init] were written by `push` and never moved out.
            unsafe { slot.assume_init_drop() };
        }
    }
}
```

Audit questions:
- Is `init` incremented only after the write, and decremented before/after moving out consistently?
- If user code panics between a read-out and the count update, is the element dropped twice or not at all?
- Are copies out of the buffer done with `ptr::read` (bitwise move) and the count adjusted so `Drop` does not drop the moved value?

### Reading into uninitialized buffers

APIs that fill buffers should take `&mut [MaybeUninit<u8>]` (or `BorrowedBuf`) rather than `&mut [u8]`, because creating a `&mut [u8]` asserts the bytes are initialized `u8`s.

## Send and Sync

- `T: Send` — a `T` may be moved to another thread.
- `T: Sync` — `&T` may be shared across threads (equivalently, `&T: Send`).
- Both are auto traits: derived structurally unless a field opts out (raw pointers, `Rc`, `Cell`/`RefCell` are not `Sync`; `Rc`, raw pointers are not `Send`).

### When a manual impl is needed

Usually when a type holds a raw pointer or wraps a C handle and the author knows an invariant the compiler cannot see.

```rust
use std::ptr::NonNull;

pub struct Buf<T> {
    ptr: NonNull<T>,
    len: usize,
    cap: usize,
}

// SAFETY: `Buf<T>` uniquely owns its allocation, like `Vec<T>`. Moving it to
// another thread moves `T` values, which is sound iff `T: Send`.
unsafe impl<T: Send> Send for Buf<T> {}

// SAFETY: sharing `&Buf<T>` across threads only allows shared access to the
// `T` elements, which is sound iff `T: Sync`.
unsafe impl<T: Sync> Sync for Buf<T> {}
```

### Audit questions for `unsafe impl Send`/`Sync`

- **Ownership.** Does the type uniquely own the pointed-to data, or could another handle alias it on another thread?
- **Bounds.** Are generic parameters correctly bounded? Missing `T: Send` lets `Buf<Rc<u32>>` cross threads.
- **Interior mutability.** Is shared mutation synchronized (atomics, locks)? `Cell`/`RefCell` are not `Sync` for this reason.
- **Reference counts.** Non-atomic counts (`Rc`) must not be cloned or dropped from multiple threads.
- **Thread affinity.** Some OS/GUI/C library handles must be used on the thread that created them; such types must not be `Send`.
- **Destructors.** Is `Drop` safe to run on a different thread than construction?
- **Negative reasoning.** If you deliberately want to opt out, use a marker field such as `PhantomData<*const ()>` (not `Send`/`Sync`) or `PhantomData<Rc<()>>` rather than a manual negative impl.

### Testing thread safety

- Compile-fail tests can assert that a type is *not* `Send`/`Sync` where intended.
- Miri detects data races in executed concurrent tests; exercise sharing from multiple threads.

## Quick drop-safety checklist

- [ ] Each allocation freed exactly once with the allocator that created it.
- [ ] Each initialized element dropped exactly once.
- [ ] Panic between "move out" and "mark moved" handled.
- [ ] `ManuallyDrop` contents dropped or intentionally leaked, never both dropped and moved.
