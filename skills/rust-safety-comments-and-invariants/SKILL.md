---
name: rust-safety-comments-and-invariants
description: Use this when writing or reviewing # Safety docs on unsafe fn or unsafe trait, // SAFETY comments on unsafe blocks and unsafe impls, module or type-level safety invariants, or when enabling clippy::undocumented_unsafe_blocks, clippy::multiple_unsafe_ops_per_block, and clippy::missing_safety_doc.
---

# Rust Safety Comments and Invariants

A safety comment is the written proof that an `unsafe` operation's preconditions hold. If a reviewer cannot verify the comment without re-deriving the proof from scratch, or the comment only restates what the code does, the comment has failed. Pair comments with documented invariants so the proof has named facts to cite.

## When to Use (and When Not To)

**Use when:**
- Adding or changing `unsafe fn`, `unsafe trait`, `unsafe impl`, or any `unsafe` block.
- Reviewing unsafe code whose comments say "this is safe" or merely repeat the call.
- Introducing lint gates for unsafe documentation in CI.
- Designing a type whose private fields uphold a soundness invariant (e.g. length <= capacity, UTF-8, initialized prefix).

**Do not use when:**
- The task is deciding whether the code is actually sound — use `rust-unsafe-soundness-audit` first; comments record a proof, they do not create one.
- The task is running Miri — use `rust-miri-ub-checking`.
- The comment is ordinary explanation of safe code; use normal doc comments.

## Rules

1. **Every `unsafe fn` and `unsafe trait` gets a `# Safety` section** in its doc comment listing every condition the caller must uphold. Phrase conditions as caller obligations ("`ptr` must be…"), not implementation notes.
2. **Every `unsafe` block gets a `// SAFETY:` comment** placed immediately above (or at the end of the opening line) explaining why each precondition holds **here**.
3. **Every `unsafe impl` gets a `// SAFETY:` comment** explaining why the trait's contract holds for this type, including generic bounds.
4. **Prove, don't narrate.** "Calls `get_unchecked`" is narration. "`i < len` because the loop is `for i in 0..len`" is a proof.
5. **Cite named facts.** Refer to checks performed above, caller obligations from `# Safety`, or a documented invariant ("Invariant: `self.len <= self.buf.len()`").
6. **Document invariants at the type or module level** and keep the fields that uphold them private. List every method that relies on or must restore each invariant.
7. **One unsafe operation per `unsafe` block** where practical, so each comment covers one contract and later edits cannot silently add an unchecked operation to an existing block.
8. **Keep comments next to the code they justify.** If a refactor moves a check away from the unsafe use, update or re-establish the comment.
9. **Enforce mechanically** with lints (below); treat lint failures as review blockers for unsafe code.

## Lints

```rust
// Crate root (lib.rs / main.rs)
#![warn(clippy::undocumented_unsafe_blocks)]
#![warn(clippy::multiple_unsafe_ops_per_block)]
#![warn(clippy::missing_safety_doc)]
```

Or in CI:

```bash
cargo clippy --all-targets -- \
  -W clippy::undocumented_unsafe_blocks \
  -W clippy::multiple_unsafe_ops_per_block \
  -W clippy::missing_safety_doc
```

- `undocumented_unsafe_blocks`: unsafe blocks and `unsafe impl`s lacking a `// SAFETY:` comment.
- `missing_safety_doc`: public `unsafe fn` lacking a `# Safety` doc section.
- `multiple_unsafe_ops_per_block`: more than one unsafe operation in a single block.

These lints are allow-by-default; enable them explicitly. See [references/clippy-unsafe-lints.md](references/clippy-unsafe-lints.md).

## Before / After

### `# Safety` on an `unsafe fn`

```rust
// Before: no contract; callers cannot know what is required.
pub unsafe fn read_u32_le(ptr: *const u8) -> u32 {
    unsafe { (ptr as *const u32).read_unaligned() }.to_le()
}
```

```rust
// After: contract stated; note it does not require alignment.
/// Reads a little-endian `u32` from `ptr`.
///
/// # Safety
///
/// - `ptr` must be non-null and valid for reads of 4 bytes.
/// - The 4 bytes must be initialized.
/// - The 4-byte range must lie within a single allocated object.
/// - No mutable access to those bytes may occur for the duration of the call.
pub unsafe fn read_u32_le(ptr: *const u8) -> u32 {
    // SAFETY: caller guarantees `ptr` is readable for 4 initialized bytes;
    // `read_unaligned` imposes no alignment requirement.
    u32::from_le_bytes(unsafe { ptr.cast::<[u8; 4]>().read_unaligned() })
}
```

### `// SAFETY:` that proves rather than narrates

```rust
// Before: restates the code.
fn first_or_zero(v: &[u32]) -> u32 {
    if v.is_empty() { return 0; }
    // SAFETY: get_unchecked is used here.
    unsafe { *v.get_unchecked(0) }
}

// After: cites the fact that establishes the precondition.
fn first_or_zero(v: &[u32]) -> u32 {
    if v.is_empty() { return 0; }
    // SAFETY: the empty case returned above, so `v.len() >= 1` and index 0 is in bounds.
    unsafe { *v.get_unchecked(0) }
}
```

### Type-level invariant

```rust
/// A byte buffer guaranteed to contain valid UTF-8.
///
/// # Invariants
///
/// - `bytes` always contains valid UTF-8.
///
/// All fields are private; every method that writes `bytes` must preserve UTF-8.
pub struct Utf8Buf {
    bytes: Vec<u8>,
}

impl Utf8Buf {
    pub fn as_str(&self) -> &str {
        // SAFETY: invariant guarantees `bytes` is valid UTF-8.
        unsafe { std::str::from_utf8_unchecked(&self.bytes) }
    }

    pub fn push_str(&mut self, s: &str) {
        // Preserves the invariant: appending valid UTF-8 to valid UTF-8 yields valid UTF-8.
        self.bytes.extend_from_slice(s.as_bytes());
    }
}
```

A safe `as_str` is `std::str::from_utf8(&self.bytes).expect("invariant")` if the cost is acceptable; prefer safe code when it is not on a hot path.

### Splitting multi-op blocks

```rust
// Before: one block, three contracts, one vague comment.
unsafe fn swap_and_view(p: *mut u32, i: usize, j: usize, len: usize) {
    unsafe {
        let a = *p.add(i);
        let b = *p.add(j);
        std::ptr::swap(p.add(i), p.add(j));
        std::slice::from_raw_parts(p, len);
    }
}

// After: each operation carries its own justification.
unsafe fn swap_and_view(p: *mut u32, i: usize, j: usize, len: usize) {
    // SAFETY: `i < len` by caller contract; `p` points to `len` initialized elements.
    let a = unsafe { *p.add(i) };
    // SAFETY: `j < len` by caller contract.
    let b = unsafe { *p.add(j) };
    // SAFETY: `i, j < len`; both offsets are in the same allocation and `swap` allows overlap.
    unsafe { std::ptr::swap(p.add(i), p.add(j)) };
}
```

### `unsafe impl`

```rust
pub struct MyHandle { raw: *mut core::ffi::c_void }

/// # Safety
///
/// Implementors must return a pointer that stays valid and aligned for `Self`
/// until the handle is destroyed, and must not be freed by the caller.
pub unsafe trait RawHandle {
    fn as_raw(&self) -> *mut core::ffi::c_void;
}
```

```rust
pub struct MyHandle { raw: *mut core::ffi::c_void }

/// # Safety
///
/// Implementors must return a pointer that stays valid and aligned for
/// `Self` for as long as the implementor lives, and that borrowers never free.
pub unsafe trait RawHandle {
    fn as_raw(&self) -> *mut core::ffi::c_void;
}

// SAFETY: `OwnedFd`-like wrapper keeps the descriptor open for its lifetime;
// the raw value is never closed by borrowers.
unsafe impl RawHandle for MyHandle {
    fn as_raw(&self) -> *mut core::ffi::c_void { self.raw }
}
```

## Common Anti-Patterns

- **Narration:** `// SAFETY: calling from_raw_parts`.
- **Assertion without reason:** `// SAFETY: this is safe`, `// SAFETY: trust me`.
- **Blanket comment over a large block** covering several operations with different contracts.
- **Comment cites a check that a later edit removed** or moved after the unsafe use.
- **`# Safety` describes what the function does** instead of what the caller must guarantee.
- **Public fields on a type with soundness invariants**, letting safe code break them.
- **`#[allow(clippy::missing_safety_doc)]`** to silence the lint instead of writing the doc.
- **Unsafe `unsafe trait` without documenting implementor obligations.**

## Stop Rules

- **Stop and do not approve** an unsafe block whose `// SAFETY:` comment cannot be matched to each precondition of the operations inside.
- **Stop and fix the code, not the comment,** if writing the proof reveals a missing check.
- **Stop and request a type/module invariant** when the same justification is repeated across several methods without a named invariant.
- **Stop and report `Not run`** for clippy lints if clippy is unavailable; do not claim lint compliance.

## References

- [references/safety-comment-templates.md](references/safety-comment-templates.md) — Fill-in templates for `# Safety`, `// SAFETY:`, invariants, and `unsafe trait`/`unsafe impl` docs, with weak vs strong examples.
- [references/clippy-unsafe-lints.md](references/clippy-unsafe-lints.md) — Enabling and configuring the unsafe documentation lints, CI usage, and justified exceptions.
