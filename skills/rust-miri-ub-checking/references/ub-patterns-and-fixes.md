# Common UB Patterns Caught by Miri (and Fixes)

## 1. Uninitialized Memory (`MaybeUninit`)

**UB:** Creating a `&mut [T]` slice over uninitialized buffer memory to pass to `Read::read`.
**Fix:** Keep uninitialized regions as `&mut [MaybeUninit<u8>]` (or `BorrowedBuf`), write via `MaybeUninit::write` / `ptr::write`, and only call `assume_init_ref` / `assume_init_mut` on the initialized prefix.

```rust
use std::mem::MaybeUninit;

pub fn init_array<const N: usize>(f: impl Fn(usize) -> u32) -> [u32; N] {
    let mut buf: [MaybeUninit<u32>; N] = [const { MaybeUninit::uninit() }; N];
    for (i, slot) in buf.iter_mut().enumerate() {
        slot.write(f(i));
    }
    // SAFETY: Every element 0..N was initialized in the loop above.
    unsafe { buf.map(|slot| slot.assume_init()) }
}
```

## 2. Unaligned Reads from Byte Slices or Packed Structs

**UB:** Casting `&[u8]` pointer to `*const u32` and dereferencing `*ptr`, or taking `&packed.field`.
**Fix:** Use `u32::from_le_bytes` on a `[u8; 4]` slice, or `ptr::read_unaligned(&raw const packed.field)`.

## 3. Interior Mutability Without `UnsafeCell`

**UB:**
```rust
// UB: mutating behind &T without UnsafeCell
let x = 1u32;
let p = &x as *const u32 as *mut u32;
unsafe { *p = 2; }
```
**Fix:** Wrap the mutable field in `UnsafeCell<T>` (or standard abstractions like `Cell`, `RefCell`, `AtomicU32`, `Mutex`).

## 4. Pointer Provenance Loss

**UB:** Packing a tag into low bits by casting `ptr as usize`, masking, and casting `usize as *mut T`.
**Fix:** Use strict provenance methods (`ptr.map_addr(|a| a & !0b11)`) so the resulting pointer retains the original allocation's provenance.

## 5. Data Races on Non-Atomic Memory

Miri implements the C++20/Rust memory model, including relaxed ordering and weak memory effects. If two threads access the same location without synchronization and at least one is a write, Miri flags a data race immediately. Fix with proper `Ordering::Acquire`/`Release` pairs or a `Mutex`.
