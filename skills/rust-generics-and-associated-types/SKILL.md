---
name: rust-generics-and-associated-types
description: Design generic Rust APIs - choose generic type parameters versus associated types, use generic associated types (GATs) where an associated type must be generic over a lifetime or type, pick impl Trait versus dyn Trait for arguments and returns, use turbofish only where inference fails, and simplify over-generic signatures. Use when defining generic functions, structs, or traits, when a trait must be implemented multiple times for one type, when returning iterators or closures, when type annotations are required (E0282, E0283), or when reviewing generic API design.
---

# Rust Generics and Associated Types

## Overview

Generics let one definition serve many types. The key design choice is where the type varies: a **type parameter** can differ per use, while an **associated type** is fixed once a trait is implemented for a type. Return-position `impl Trait` hides a single concrete type; `dyn Trait` allows different concrete types behind one pointer at runtime.

**Core principle:** put a type in a parameter when a type can implement the trait several times with different choices; make it associated when there is one natural choice per implementing type.

## When to Use

- Writing generic functions, structs, or traits.
- Deciding between type parameters and associated types in a trait.
- Returning iterators, closures, or futures without naming complex types.
- Choosing static dispatch (`impl Trait`, generics) vs dynamic dispatch (`dyn Trait`).
- `E0282` / `E0283` (type annotations needed), `E0107` (wrong number of generic arguments), or turbofish confusion.

## Rules

1. **Use an associated type when each implementing type has one output.** `Iterator::Item` is the classic case: an iterator yields one item type.
2. **Use a trait type parameter when one type can implement the trait for several types.** `From<T>` and `AsRef<T>` use parameters because a type converts from many sources.
3. **Accept generics in arguments** (`impl Trait` or `<T: Trait>`) for static dispatch; use `&dyn Trait` when the caller needs to pass different types through one code path or reduce code size.
4. **Return `impl Trait`** when the function returns one concrete type that is unnameable or verbose (closures, iterator adapters).
5. **Return `Box<dyn Trait>`** when different branches return different concrete types.
6. **Bound only what the body needs.** Extra bounds restrict callers and leak into public APIs.
7. **Prefer `where` clauses** for readability when bounds are long.
8. **Use turbofish (`::<T>`) only when inference cannot decide**, and prefer annotating the binding when that reads better.

## Type parameter vs associated type

```rust
// Associated type: one Item per iterator type.
trait SimpleIter {
    type Item;
    fn next_item(&mut self) -> Option<Self::Item>;
}

// Type parameter: one type can convert from several sources.
trait ConvertFrom<T> {
    fn convert_from(value: T) -> Self;
}
```

If `Iterator` used a type parameter, calling `next` could be ambiguous because several impls might apply.

## impl Trait in argument vs return position

```rust
// Argument position: caller chooses the type; equivalent to a generic parameter.
fn print_all(items: impl IntoIterator<Item = u32>) {
    for x in items { println!("{x}"); }
}

// Return position: the function chooses one concrete type.
fn evens(limit: u32) -> impl Iterator<Item = u32> {
    (0..limit).filter(|x| x % 2 == 0)
}
```

Return-position `impl Trait` is a single hidden type. Two branches returning different iterator adapter types fail with `E0308`:

```rust
// E0308: if and else have incompatible types
// fn make(b: bool) -> impl Iterator<Item = i32> {
//     if b { (0..3).map(|x| x) } else { 0..3 }
// }

// Fixed: box the iterator.
fn make(b: bool) -> Box<dyn Iterator<Item = i32>> {
    if b { Box::new((0..3).map(|x| x)) } else { Box::new(0..3) }
}
```

Alternatively, make both branches the same type, for example by using an enum of iterators.

## Generic associated types (GATs)

GATs let an associated type take lifetime or type parameters. Stable since Rust 1.65.

```rust
trait LendingIterator {
    type Item<'a> where Self: 'a;
    fn next(&mut self) -> Option<Self::Item<'_>>;
}

struct Windows<'w> { data: &'w [u8], pos: usize }

impl<'w> LendingIterator for Windows<'w> {
    type Item<'a> = &'a [u8] where Self: 'a;

    fn next(&mut self) -> Option<Self::Item<'_>> {
        if self.pos + 2 > self.data.len() { return None; }
        let window = &self.data[self.pos..self.pos + 2];
        self.pos += 1;
        Some(window)
    }
}
```

A lending iterator can yield items that borrow from the iterator itself, which plain `Iterator` cannot express. Use GATs only when this relationship is needed; they make signatures harder to read and can complicate bounds.

## Turbofish and inference

```rust
fn demo() {
    let nums: Vec<i32> = "1 2 3".split(' ').map(|s| s.parse().unwrap()).collect(); // annotate binding
    let nums2 = "1 2 3".split(' ').map(|s| s.parse::<i32>().unwrap()).collect::<Vec<_>>(); // turbofish
    assert_eq!(nums, nums2);
}
```

`E0282` (type annotations needed) and `E0283` (type annotations needed, multiple applicable items) mean inference has too little information. Add an annotation at the binding or a turbofish on the call that produces the value.

## Avoiding over-generic signatures

```rust
// Over-generic: accepts anything convertible, hides what is stored, and may allocate.
fn greet_generic<S: Into<String>>(name: S) -> String {
    format!("hello {}", name.into())
}

// Simpler when the function only reads the string.
fn greet(name: &str) -> String {
    format!("hello {name}")
}
```

Use `impl Into<String>` when the function stores the owned string and wants to accept both `String` and `&str` without forcing callers to allocate.

Details: [references/parameters-vs-associated-types.md](references/parameters-vs-associated-types.md) and [references/impl-trait-dyn-and-turbofish.md](references/impl-trait-dyn-and-turbofish.md).

## Anti-patterns

- Type parameters on traits where each implementor has one natural choice, forcing turbofish at every call.
- Associated types where implementors legitimately need several implementations.
- Generic parameters used only once, which could be a concrete type.
- Bounds copied from callers that the function body does not need.
- Returning `Box<dyn Trait>` when one concrete type would do, adding allocation and losing static dispatch.
- Returning `impl Trait` and then needing different types per branch.
- Adding GATs for ordinary cases that plain associated types handle.

## Stop Rules

- Stop and ask before changing a public generic signature (parameter to associated type or the reverse, adding bounds), which can break callers.
- If a design needs specialization or overlapping impls, stop and propose an alternative; specialization is not stable.
- If generic code must be dyn compatible, check trait object rules (see `rust-trait-design-and-coherence`).

## Verification Checklist

- [ ] Type parameters vs associated types chosen by whether multiple impls per type make sense
- [ ] Bounds minimal and readable
- [ ] Return types use `impl Trait` only for a single concrete type
- [ ] Turbofish used only where needed
- [ ] Public API changes reviewed for caller impact
- [ ] `cargo check --all-targets` and `cargo test` pass
- [ ] `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps` passes

## References

- [references/parameters-vs-associated-types.md](references/parameters-vs-associated-types.md): decision guide, examples from std, GATs, and bounds.
- [references/impl-trait-dyn-and-turbofish.md](references/impl-trait-dyn-and-turbofish.md): impl Trait, dyn Trait, returning iterators and closures, and inference annotations.
