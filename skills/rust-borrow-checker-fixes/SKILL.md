---
name: rust-borrow-checker-fixes
description: Diagnose and fix Rust borrow-checker and ownership errors such as E0382 (use of moved value), E0499 and E0502 (conflicting borrows), E0505 and E0506 (move or assign while borrowed), E0507 and E0509 (moving out of a reference or Drop type), E0597 and E0716 (does not live long enough, temporary dropped), and E0515 (returning a reference to a local). Use when rustc rejects code for ownership, borrowing, or lifetime-of-borrow reasons. Fixes the ownership structure with reborrowing, borrow splitting, narrower scopes, and moves, instead of blind .clone() or Rc<RefCell<_>>.
---

# Rust Borrow Checker Fixes

## Overview

A borrow-checker error is the compiler reporting that the current ownership shape cannot be proven safe. The durable fix changes that shape: who owns the value, how long each borrow lasts, and which part of a structure each borrow touches. Adding `.clone()`, `Rc<RefCell<_>>`, or `'static` can silence the error while keeping the design problem, adding cost, or moving a compile-time failure to a runtime panic.

**Core principle:** read the whole diagnostic (primary span, the "borrow occurs here" / "move occurs here" notes, and the help text), name the conflict, then restructure. Compile and run the existing tests after each fix.

## When to Use

- `rustc` reports an ownership, borrow, or borrow-lifetime error.
- A previous fix "worked" by cloning or wrapping in `Rc<RefCell<_>>` and you need to check whether that was justified.
- Code uses indices or deferred mutation to dodge the borrow checker and has become hard to follow.

**When NOT to use:** the code compiles but behaves wrongly (use `rust-systematic-debugging`), or the question is purely about lifetime annotations and elision (use `rust-lifetime-elision-and-bounds`).

## Workflow

1. **Reproduce** with `cargo check --all-targets` (tests and examples can fail where the library passes). Record the error code.
2. **Read the notes.** Identify the owner, the first borrow or move, and the conflicting use. The conflict is usually between two spans, not one.
3. **Classify** the error with the table below.
4. **Apply the structural fix** for that class. Change one conflict at a time.
5. **Re-run** `cargo check --all-targets`. A fix can expose the next conflict; repeat from step 2.
6. **Verify behaviour** with `cargo test`, and `cargo clippy --all-targets` when installed (it flags needless clones and needless borrows).

## Error Classes and Structural Fixes

| Code | Meaning | First fixes to try |
|---|---|---|
| `E0382` | Use of moved value (including partially moved structs) | Borrow instead of moving; move the use before the move; clone only if an independent copy is really needed; destructure once instead of moving field by field. |
| `E0499` | Mutable borrow while already mutably borrowed | End the first borrow before the second (NLL ends a borrow at its last use); split borrows across distinct fields; use `split_at_mut`, `iter_mut`, or entry APIs instead of two overlapping `&mut`. |
| `E0502` | Mutable borrow while an immutable borrow is live | Move the read of the immutable borrow before the mutation; copy out a `Copy` value; compute the needed data first, then mutate. |
| `E0505` | Move out while borrowed | Use the borrow first, then move; move before creating the borrow if order allows. |
| `E0506` | Assign to a value while it is borrowed | Finish using the borrow, then assign; or assign to a different binding. |
| `E0507` | Move out of a borrowed value (behind `&`, index, `*`) | Borrow the inner value (`as_ref`, `as_deref`, `match opt { Some(s) => ... }` on a reference gives `&T`); `clone()`/`copied()` when owned data must leave; `take()`/`mem::replace`/`swap_remove` when you own the container. |
| `E0509` | Move out of a type that implements `Drop` | Borrow the field, clone it, or use `mem::take`/`mem::replace` so the destructor still sees a valid value. |
| `E0597` | Borrowed value does not live long enough | Make the owner live longer (declare it earlier/outer); shorten the borrow; return owned data. |
| `E0716` | Temporary value dropped while borrowed | Bind the temporary to a `let` so it lives to the end of the statement's block. |
| `E0515` | Returning a reference to a local variable | Return the owned value, or return a reference to data the caller passed in. |

Related: `E0596` (cannot borrow as mutable, the binding or reference is not `mut`) and `E0594` (assigning through a shared `&`). Details and worked examples: [references/error-code-fixes.md](references/error-code-fixes.md).

## Fix Patterns

### Let the last use end the borrow (NLL)

```rust
// E0502: `first` is used after `push`.
// let mut v = vec![1, 2];
// let first = &v[0];
// v.push(3);
// println!("{first}");

// Fixed: read what you need, then mutate.
let mut v = vec![1, 2];
let first = v[0];
v.push(3);
println!("{first}");
```

If the reference is not used after the mutation, simply reordering the statements also works.

### Split borrows across fields

The borrow checker tracks disjoint struct fields separately when it sees the field accesses directly, but not through method calls that take `&mut self`.

```rust
struct World { entities: Vec<u32>, log: Vec<String> }

impl World {
    // E0502: method borrows all of self while `self.entities` is borrowed.
    // fn bad(&mut self) {
    //     for e in &self.entities {
    //         self.log_entity(*e);
    //     }
    // }
    // Fixed: borrow the fields directly inside the loop body.
    fn good(&mut self) {
        for e in &self.entities {
            self.log.push(e.to_string());
        }
    }
}
```

When a method must be called, pass the other field's data in, or split the struct into smaller structs with their own methods.

### Borrow instead of moving out (E0507)

```rust
// E0507: cannot move out of index of `Vec<String>`.
fn first_bad(v: &Vec<String>) -> String { v[0].clone() } // hides the question: is ownership needed?

// If the caller only reads, return a borrow.
fn first(v: &[String]) -> Option<&str> { v.first().map(String::as_str) }
```

Also prefer `&[T]` and `&str` parameters over `&Vec<T>` and `&String`.

### Take ownership out of a container you own

```rust
use std::collections::HashMap;

fn remove_or_default(map: &mut HashMap<String, Vec<u8>>, key: &str) -> Vec<u8> {
    map.remove(key).unwrap_or_default()
}

fn clear_slot(slot: &mut Option<String>) -> Option<String> {
    slot.take()
}
```

### Keep temporaries alive (E0716)

```rust
// E0716: temporary `String` dropped at the end of the statement.
let r = String::from("a").as_str();

// Fixed: bind the owner first.
let owned = String::from("a");
let r = owned.as_str();
```

### Two mutable accesses to one slice

```rust
let mut v = [1, 2, 3, 4];
let (left, right) = v.split_at_mut(2);
left[0] += right[0];
```

More patterns (entry API, `mem::take`, indices instead of references, collecting first): [references/ownership-restructure-patterns.md](references/ownership-restructure-patterns.md).

## When a Clone or Shared Ownership Is Acceptable

- The value is genuinely needed in two places that outlive each other (for example, stored in two owners), and it is cheap or reference-counted by design.
- Crossing a thread or task boundary that requires `'static` owned data (`Arc<T>` for sharing, owned `String`/`Vec` instead of borrows).
- A public API contract requires returning owned data.

Even then, clone at the boundary where ownership is needed, not at every use, and say why in a short comment if it is not obvious. `Rc<RefCell<T>>` is a design choice for shared mutable graphs, not a borrow-checker escape hatch; see `rust-interior-mutability` and `rust-smart-pointers-and-cow` if that design is really intended.

## Anti-patterns

- Adding `.clone()` to every error site without checking whether a borrow would do.
- Wrapping fields in `Rc<RefCell<_>>` to avoid thinking about who owns what; this trades compile errors for possible runtime `BorrowMutError` panics.
- Using `unsafe` or raw pointers to bypass a borrow error.
- Storing indices and re-indexing repeatedly to dodge borrows when a restructured loop is clearer (indices are fine when the algorithm needs them).
- Adding lifetime parameters or `'static` bounds to "fix" an ownership conflict.
- Changing a public signature to satisfy the compiler without checking callers and semver impact.
- Adding `#[allow(...)]` or suppressing warnings instead of fixing the cause.

## Stop Rules

- Stop and ask before a fix that changes a public API, adds a dependency, or introduces `unsafe`.
- If the error comes from a macro expansion or generated code, inspect the expanded code (`cargo expand` when installed) before editing.
- If the conflict is inherent to the data model (for example, a graph with cycles), stop restructuring locally and propose an ownership design (arena with indices, `Rc<RefCell<_>>` with `Weak`) for approval.

## Verification Checklist

- [ ] Original error reproduced and error code recorded
- [ ] Conflicting spans identified from the diagnostic notes
- [ ] Fix restructures ownership, borrow scope, or field access rather than hiding the conflict
- [ ] Any remaining `.clone()` or shared ownership is justified
- [ ] `cargo check --all-targets` passes with no new warnings
- [ ] `cargo test` passes, including doctests
- [ ] `cargo clippy --all-targets` passes when installed
- [ ] Public signatures unchanged, or the change was approved

## References

- [references/error-code-fixes.md](references/error-code-fixes.md): each error code with a minimal failing example and the structural fix.
- [references/ownership-restructure-patterns.md](references/ownership-restructure-patterns.md): reborrowing, split borrows, NLL, entry API, `mem::take`, and index-based designs.
