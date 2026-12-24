---
name: rust-miri-ub-checking
description: Run cargo +nightly miri test on unsafe Rust code to detect Undefined Behavior — stacked and tree borrows aliasing violations, uninitialized memory reads, alignment UB, invalid provenance, data races, and memory leaks. Use whenever writing, modifying, or reviewing unsafe blocks, raw pointers, custom allocators, FFI boundaries, or lock-free data structures.
---

# Rust Miri UB Checking

Miri interprets Rust's MIR and dynamically checks for Undefined Behavior (UB) that `rustc` and normal tests cannot catch. If a test exercises `unsafe` code and passes under `cargo test` but fails under Miri, the code has UB — even if it "happens to work" today.

## When to Use (and When Not To)

**Use when:**
- Adding, modifying, or reviewing any `unsafe` block, raw pointer manipulation, `MaybeUninit`, `NonNull`, `UnsafeCell`, `transmute`, or custom data structure.
- Testing lock-free / atomic concurrency logic for data races (weak memory model + thread preemption checks).
- Verifying `Drop` implementations and custom allocations for memory leaks or double-frees.

**Do not use when:**
- Code calls foreign C/C++ functions via FFI — Miri cannot execute external native symbols (test the pure-Rust pointer/layout logic separately under Miri, and use ASan/UBSan/Valgrind for the C FFI side).
- A crate contains zero `unsafe` code and does not wrap low-level primitives (Miri still runs, but offers little beyond `cargo test`).
- Tests rely on wall-clock timing, networking, or OS syscalls blocked by Miri's isolation mode without a pure-memory test harness.

## Core Rules

1. **Exercise every `unsafe` code path in unit tests first.** Miri is a dynamic analyzer: it only checks code paths actually executed during `cargo +nightly miri test`. Cover empty, single-element, growth/reallocation, drop, panic-unwind, and concurrent paths.
2. **Never silence Miri by skipping the failing test with `#[cfg(not(miri))]`.** Only use `#[cfg(miri)]` to scale down iteration counts (e.g., 50 iterations instead of 100,000) or to skip FFI/OS-isolated tests that Miri genuinely cannot execute.
3. **Create raw pointers directly without intermediate references.** Use `&raw const place` / `&raw mut place` (Rust 2024 / 1.82+) or `core::ptr::addr_of!` / `addr_of_mut!` instead of `&mut x as *mut _` when working with uninitialized, unaligned, or aliased memory.
4. **Preserve pointer provenance.** Do not round-trip pointers through `usize` unless using strict provenance APIs (`ptr.addr()`, `ptr.with_addr(...)`, `ptr.map_addr(...)`). Run with `-Zmiri-strict-provenance`.
5. **Check both Stacked Borrows (default) and Tree Borrows.** If code fails Stacked Borrows, understand why before assuming it is a false positive; test under `-Zmiri-tree-borrows` to see if it violates both models.
6. **Test panic safety and leak freedom.** Include a test where a user-supplied `Clone` or `Drop` panics mid-operation; Miri checks both unwind soundness and that no allocations leak.

## Before / After

### Bad: intermediate `&mut` invalidates sibling pointer (Stacked Borrows UB)

```rust
pub fn swap_pair(arr: &mut [u32; 2]) {
    let p0: *mut u32 = &mut arr[0];
    // Creating a second &mut from `arr` invalidates `p0` under Stacked Borrows!
    let p1: *mut u32 = &mut arr[1];
    unsafe {
        std::ptr::swap(p0, p1); // UB: p0 tag was popped from borrow stack
    }
}
```

### Good: derive both pointers from one base raw pointer

```rust
pub fn swap_pair(arr: &mut [u32; 2]) {
    let base: *mut u32 = arr.as_mut_ptr();
    unsafe {
        let p0 = base;
        let p1 = base.add(1);
        std::ptr::swap(p0, p1);
    }
}
```

### Essential Commands

```bash
# Install Miri component on nightly
rustup +nightly component add miri

# Run all unit & integration tests under Miri
cargo +nightly miri test

# Run with strict provenance and symbolic alignment checks
MIRIFLAGS="-Zmiri-strict-provenance -Zmiri-symbolic-alignment-check" cargo +nightly miri test

# Test concurrent code with randomized thread preemption
MIRIFLAGS="-Zmiri-preemption-rate=0.5" cargo +nightly miri test --test concurrency

# Compare against Tree Borrows model
MIRIFLAGS="-Zmiri-tree-borrows" cargo +nightly miri test
```

## Common Anti-Patterns

- **Treating "passes `cargo test --release`" as proof of soundness.** Optimizers exploit UB silently; UB often appears only after a compiler upgrade or inlining change.
- **Casting `&T` to `*mut T` and mutating without `UnsafeCell`.** Writing through a pointer derived from a shared reference outside `UnsafeCell` is immediate UB.
- **Reading unaligned packed struct fields via references.** Even creating `&packed.field` is UB if misaligned; use `&raw const packed.field` + `ptr::read_unaligned`.
- **Wrapping `#[cfg(not(miri))]` around a test that actually caught UB.** That hides a real soundness bug instead of fixing it.
- **Forgetting `MaybeUninit` drop/init rules.** Calling `MaybeUninit::assume_init()` on partially initialized structs or uninitialized padding-sensitive enums (e.g., `bool`, `NonZeroU8`) is immediate UB.

## Stop Rules

- **Stop and fix the UB** whenever Miri reports an error — never rationalize a Miri error as "probably fine on x86_64".
- **Stop and isolate FFI** if Miri aborts with `unsupported operation: can't call foreign function` — split pure-Rust layout/state tests from FFI integration tests so Miri still verifies the Rust side.
- **Stop and report `Not run`** if `nightly` or the `miri` component is unavailable in the current environment.

## References

- [references/miri-flags-and-borrow-models.md](references/miri-flags-and-borrow-models.md) — Key `MIRIFLAGS`, Stacked Borrows vs Tree Borrows, isolation mode, and `#[cfg(miri)]` iteration scaling.
- [references/ub-patterns-and-fixes.md](references/ub-patterns-and-fixes.md) — Concrete fixes for aliasing, `MaybeUninit`, unaligned access, provenance, data races, and leaks caught by Miri.
