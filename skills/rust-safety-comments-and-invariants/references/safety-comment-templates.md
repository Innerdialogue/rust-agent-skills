# Safety Comment Templates

Fill in the brackets. Delete lines that do not apply. Every bracket must become a concrete fact.

## `unsafe fn`

```rust
/// [One-line summary of behaviour.]
///
/// # Safety
///
/// The caller must guarantee:
///
/// - [Pointer validity: non-null, aligned, dereferenceable for N bytes/elements.]
/// - [Initialization and validity of the pointed-to data.]
/// - [Aliasing: no other access to the memory for the duration / lifetime.]
/// - [Bounds: index/length relationships.]
/// - [Lifetime: data outlives the returned reference.]
/// - [Thread/affinity constraints, if any.]
pub unsafe fn name(/* ... */) { /* ... */ }
```

## `unsafe` block

```rust
// SAFETY:
// - [Precondition 1] holds because [check above / caller obligation / invariant].
// - [Precondition 2] holds because [...].
unsafe { /* one unsafe operation */ }
```

Short form when one fact suffices:

```rust
impl Buf {
    /// # Safety
    /// `idx` must be less than `self.len`.
    unsafe fn get(&self, idx: usize) -> u32 {
        // SAFETY: `idx < self.len` because [reason].
        unsafe { *self.ptr.add(idx) }
    }
}

struct Buf { ptr: *const u32, len: usize }
```

## Type or module invariant

```rust
//! # Safety invariants (module)
//!
//! - [Invariant 1.]
//! - [Invariant 2.]
//!
//! Unsafe code in this module may assume these. Every function that mutates
//! [fields] must restore them before returning or unwinding.

/// # Invariants
///
/// - `len <= cap`
/// - `ptr` is non-null, aligned, and owns an allocation of `cap` elements
/// - elements `0..len` are initialized
///
/// Fields are private. Methods that may temporarily break an invariant must
/// restore it before calling user code that could panic, or use a drop guard.
struct RawBuf<T> { _marker: core::marker::PhantomData<T> }
```

## `unsafe trait`

```rust
/// # Safety
///
/// Implementors must ensure:
///
/// - [Semantic contract that unsafe code relying on this trait assumes.]
/// - [Stability/validity guarantees of returned values.]
pub unsafe trait Contract { /* ... */ }
```

## `unsafe impl`

```rust
// SAFETY: [Why this type satisfies the trait's contract], including
// [generic bounds, e.g. `T: Send`, and why they are sufficient].
struct Wrapper<T>(T);

// SAFETY: [see above]
unsafe impl<T: Send> Send for Wrapper<T> {}
```

## Weak vs strong

| Weak | Strong |
| --- | --- |
| `// SAFETY: safe because we checked` | `// SAFETY: `checked_len` returned `Some` only if `n <= buf.len()`` |
| `// SAFETY: pointer is valid` | `// SAFETY: `ptr` comes from `Box::into_raw` and has not been freed; `Box` guarantees non-null and aligned` |
| `/// # Safety\n/// Reads bytes.` | `/// # Safety\n/// `src` must be valid for reads of `len` bytes and not mutated during the call.` |
| `// SAFETY: transmute is fine` | `// SAFETY: `#[repr(transparent)]` over `u32`; every `u32` bit pattern is valid` |

## Review checklist for a safety comment

- [ ] Names each precondition of each unsafe operation in the block.
- [ ] Gives a reason for each, traceable to code or docs nearby.
- [ ] Reasons remain true after the latest edit (checks not moved or removed).
- [ ] Mentions panic/unwind considerations if user code runs between state changes.
- [ ] For generic code, states why trait bounds suffice.
- [ ] Does not claim more than is proven ("always", "obviously").
