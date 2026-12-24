---
name: rust-unsafe-soundness-audit
description: Use this when auditing unsafe blocks, unsafe fn, unsafe impl, or unsafe trait implementations for undefined behavior (aliasing, provenance, alignment, validity invariants, MaybeUninit, Send/Sync, FFI), when shrinking unsafe code into small sound safe wrappers, or when checking soundness claims with Miri.
---

# Rust Unsafe Soundness Audit

An `unsafe` block is a promise by the author that every precondition of the operations inside holds. An audit checks that promise against **all** possible callers, inputs, panics, and thread interleavings — not just the happy path the tests run. Safe code that merely "works in release builds" can still be unsound.

## When to Use (and When Not To)

**Use when:**
- Reviewing or writing `unsafe { }`, `unsafe fn`, `unsafe impl`, `unsafe trait`, raw pointers, `MaybeUninit`, `transmute`, `UnsafeCell`, manual `Send`/`Sync`, or FFI shims.
- A safe public API wraps unsafe internals and you must confirm no safe input can trigger UB.
- A dependency bump, target change, or edition migration touches low-level code.

**Do not use when:**
- The goal is running and interpreting Miri in depth (flags, borrow models, isolation) — use `rust-miri-ub-checking`.
- The goal is writing the documentation that records the proof — use `rust-safety-comments-and-invariants`.
- The code is a C ABI boundary with bindgen/cbindgen — use `rust-c-ffi-bindgen-and-abi` (this skill still applies to the unsafe Rust on each side).

## Audit Workflow

1. **Inventory.** List every `unsafe` block, `unsafe fn`, `unsafe impl`, and `unsafe trait` (`rg -n '\bunsafe\b'`). Note which are reachable from safe public APIs.
2. **Draw the boundary.** For each unsafe region, identify the module or type that encapsulates it. Anything outside that boundary must not be able to break its invariants.
3. **Enumerate preconditions per operation.** Dereference, `ptr::read`/`write`, `copy`, `from_raw_parts`, `assume_init`, `transmute`, `get_unchecked`, `set_len`, `from_utf8_unchecked`, FFI call — each has its own contract (see [references/ub-audit-checklist.md](references/ub-audit-checklist.md)).
4. **Prove each precondition from facts in scope:** caller obligations (documented on `unsafe fn`), invariants maintained by private fields, prior checks, and type-system guarantees. A precondition you cannot trace to a fact is a finding.
5. **Attack the edges.** Empty inputs, zero-length slices, maximum lengths and capacity overflow, misaligned pointers, null pointers, panicking user callbacks (`Clone`, `Drop`, closures, comparators), reentrancy, concurrent access, early returns and `?` between partial updates.
6. **Check drops and unwinds.** If a panic can occur while data is partially initialized or partially moved, the drop path must not drop uninitialized or duplicate values.
7. **Minimize the surface.** Shrink each unsafe block to the single operation whose contract you are proving; move checks and safe logic outside. Replace hand-rolled unsafe with standard safe APIs or well-vetted crates where possible.
8. **Verify dynamically.** Run tests under Miri (Stacked Borrows and Tree Borrows, strict provenance). Miri only checks executed paths, so add tests for the edge cases from step 5.
9. **Record.** Write `// SAFETY:` justifications and `# Safety` docs for anything that remains unsafe.

## Core Rules

- **Aliasing.** Never create `&mut T` that overlaps another live `&T`/`&mut T` to the same memory. Derive sibling raw pointers from one base pointer (`as_mut_ptr()`, `&raw mut`) instead of reborrowing through intermediate references. Mutation behind a shared reference is allowed only through `UnsafeCell`.
- **Provenance.** A pointer carries permission to access an allocation. Casting an integer to a pointer does not grant provenance. Prefer `ptr.addr()`, `ptr.with_addr()`, `ptr.map_addr()` over `usize` round-trips when tagging or offsetting addresses.
- **Alignment and dereferenceability.** A reference or dereference requires the pointer to be non-null, aligned for `T`, and pointing to `size_of::<T>()` readable/writable bytes in one allocation. For possibly unaligned data use `read_unaligned`/`write_unaligned` and `&raw const` instead of forming a reference.
- **Validity.** Every value read as `T` must be a valid `T`: `bool` is 0 or 1, `char` is a Unicode scalar, references and `Box`/`fn` pointers are non-null (and aligned), enum discriminants are declared variants, `NonZero*` is non-zero. Zeroed memory is **not** valid for many types; use `MaybeUninit` rather than `mem::zeroed` unless the type permits all-zero.
- **Slices and strings.** `from_raw_parts(ptr, len)` requires `ptr` non-null and aligned (even for `len == 0`), the whole range in one allocation, and `len * size_of::<T>() <= isize::MAX`. `str` additionally requires valid UTF-8.
- **`MaybeUninit`.** `assume_init` is only valid when the value is fully initialized. Write with `ptr::write`/`MaybeUninit::write` (which do not drop the previous contents); drop initialized parts exactly once on the panic path. Build arrays as `[const { MaybeUninit::uninit() }; N]`.
- **Transmute.** `transmute` requires equal sizes and a valid destination value. Prefer checked byte conversions (`to_ne_bytes`/`from_ne_bytes`), `TryFrom`, or explicit field-wise construction.
- **`Send`/`Sync`.** `unsafe impl Send`/`Sync` asserts thread-transfer/sharing safety. Check raw pointers, `Rc`, interior mutability without synchronization, and thread-affine resources (e.g. handles bound to a thread or non-reentrant C state). Generic impls need bounds (`unsafe impl<T: Send> Send for MyBuf<T>`).
- **Lifetimes are not runtime guarantees.** `unsafe` code must uphold lifetimes itself; the borrow checker does not check raw pointers. Never return a reference whose data can be freed or moved while the reference is live.
- **Safe wrappers must be sound for every safe caller.** If a function is `pub` and safe, no combination of safe arguments, trait impls, or panics may cause UB. If you cannot guarantee that, make it `unsafe fn` and document the contract.

## Before / After

### Unsafe that safe code already does better

```rust
// Before: needless unsafe; the explicit empty check duplicates what safe code does,
// and the unsafe block adds an audit burden for nothing.
fn bump_first(v: &mut Vec<u32>) {
    if v.is_empty() { return; }
    unsafe { *v.get_unchecked_mut(0) += 2; }
}

// After: safe, handles the empty case explicitly.
fn bump_first(v: &mut Vec<u32>) {
    if let Some(x) = v.first_mut() {
        *x += 2;
    }
}
```

### Aliasing: raw pointer kept across a reborrow

```rust
// Raw pointer kept across a mutable reborrow of the whole slice, then used
// after that reborrow. Whether this is UB depends on the aliasing model and
// how the optimiser sees it; Miri flags this shape under Stacked Borrows.
fn bump_twice_raw_across_reborrow(v: &mut [u32; 2]) {
    let p = v.as_mut_ptr();
    let s = &mut v[..];
    s[1] += 1;
    unsafe { *p += 1; }
}

// Better: both accesses go through raw pointers derived from the same base pointer.
fn bump_twice(v: &mut [u32; 2]) {
    let p = v.as_mut_ptr();
    unsafe {
        *p.add(1) += 1;
        *p += 1;
    }
}
```

If the operation is expressible safely (`v[0] += 1; v[1] += 1;`), prefer that.

### Unchecked indexing exposed to safe callers

```rust
// Before: safe fn, but any out-of-range `i` is UB.
pub fn nth(v: &[u32], i: usize) -> u32 {
    unsafe { *v.get_unchecked(i) }
}
```

```rust
// After: either keep it safe with a checked access...
pub fn nth(v: &[u32], i: usize) -> Option<u32> {
    v.get(i).copied()
}

// ...or make the contract explicit if the unchecked path is truly required.
/// # Safety
/// `i` must be less than `v.len()`.
pub unsafe fn nth_unchecked(v: &[u32], i: usize) -> u32 {
    debug_assert!(i < v.len());
    // SAFETY: caller guarantees `i < v.len()`.
    unsafe { *v.get_unchecked(i) }
}
```

### Unsound `Send`

```rust
use std::rc::Rc;

struct Shared(Rc<u32>);
// Before: Rc's non-atomic refcount can be raced from two threads.
unsafe impl Send for Shared {}
```

```rust
use std::sync::Arc;

// After: use a thread-safe primitive; no unsafe impl needed.
struct Shared(Arc<u32>);
```

### `MaybeUninit` partial initialization with panic safety

```rust
use std::mem::MaybeUninit;

// Before: if `f` panics at i == k, elements 0..k are leaked (never dropped).
fn build_bad<T, const N: usize>(mut f: impl FnMut(usize) -> T) -> [T; N] {
    let mut out: [MaybeUninit<T>; N] = [const { MaybeUninit::uninit() }; N];
    for i in 0..N {
        out[i].write(f(i));
    }
    unsafe { out.map(|x| x.assume_init()) }
}
```

```rust
use std::mem::MaybeUninit;

struct Guard<'a, T> { slots: &'a mut [MaybeUninit<T>], init: usize }

impl<T> Drop for Guard<'_, T> {
    fn drop(&mut self) {
        for slot in &mut self.slots[..self.init] {
            // SAFETY: the first `init` slots were written and not yet moved out.
            unsafe { slot.assume_init_drop() };
        }
    }
}

fn build<T, const N: usize>(mut f: impl FnMut(usize) -> T) -> [T; N] {
    let mut out: [MaybeUninit<T>; N] = [const { MaybeUninit::uninit() }; N];
    {
        let mut g = Guard { slots: &mut out, init: 0 };
        for i in 0..N {
            g.slots[i].write(f(i));
            g.init += 1;
        }
        g.init = 0; // all initialized; disarm so the guard drops nothing
    }
    // SAFETY: every slot 0..N was written above.
    unsafe { out.map(|x| x.assume_init()) }
}
```

For simple cases, `std::array::from_fn(f)` is the safe choice.

## Running Miri

```bash
rustup +nightly component add miri
cargo +nightly miri test
MIRIFLAGS="-Zmiri-strict-provenance" cargo +nightly miri test
MIRIFLAGS="-Zmiri-tree-borrows" cargo +nightly miri test
```

- Write tests that hit empty, full, growing, dropping, and panicking paths.
- Use `#[cfg(miri)]` only to reduce iteration counts, never to skip a test that found UB.
- Miri cannot execute foreign C functions; isolate pure-Rust pointer logic into testable units.

## Common Anti-Patterns

- **"It passes tests."** UB is not required to crash; the optimizer may exploit it later.
- **Casting `&T` to `*mut T` and writing** without `UnsafeCell`.
- **`mem::zeroed::<T>()`** for types with validity requirements (`&T`, `NonZeroU32`, enums, `bool`).
- **`from_raw_parts` with a null pointer, even for empty slices.** Use `NonNull::<T>::dangling().as_ptr()`, or avoid the unsafe.
- **Trusting a length or pointer received from C or from deserialized input** without validation.
- **Manual `Send`/`Sync` to silence a compiler error** instead of fixing thread safety.
- **Large `unsafe` blocks** mixing many operations so no single precondition is locally checkable.
- **Leaking the unsafe boundary** by exposing raw pointers or `MaybeUninit` in public fields.

## Stop Rules

- **Stop and treat as unsound** if any precondition of an unsafe operation cannot be traced to a caller obligation, a maintained invariant, or a checked condition.
- **Stop and fix** whenever Miri reports UB; do not dismiss it as model strictness without a written argument.
- **Stop and escalate for human review** when soundness depends on undocumented behaviour of an external C library, a specific target ABI, or an aliasing-model detail you cannot confirm.
- **Stop and report `Not run`** for Miri if nightly or the `miri` component is unavailable; never claim Miri passed when it did not run.

## References

- [references/ub-audit-checklist.md](references/ub-audit-checklist.md) — Per-operation precondition checklist: aliasing, provenance, alignment, validity, slices, transmute, drops.
- [references/maybeuninit-and-send-sync.md](references/maybeuninit-and-send-sync.md) — `MaybeUninit` initialization and drop rules, and reasoning for manual `Send`/`Sync` impls.
