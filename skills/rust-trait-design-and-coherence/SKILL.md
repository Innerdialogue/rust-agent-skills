---
name: rust-trait-design-and-coherence
description: Design Rust traits and implementations that stay coherent and usable - respect the orphan rule (E0117) and coherence (E0119 conflicting implementations), seal traits to control who can implement them, add extension traits to foreign types, keep traits dyn-compatible when trait objects are needed (E0038), and avoid blanket-impl and supertrait pitfalls (E0034 ambiguous methods, E0046 missing items). Use when defining or evolving a trait, when an impl is rejected for orphan or overlap reasons, when dyn Trait fails, or when reviewing trait-based API design.
---

# Rust Trait Design and Coherence

## Overview

Traits are contracts plus a global uniqueness rule: for any type and trait, at most one implementation may apply. The orphan rule decides who is allowed to write an implementation, and coherence decides whether implementations overlap. Good trait design works with these rules: small, focused traits, clear ownership of each impl, and a deliberate choice between generics and trait objects.

**Core principle:** decide first who should be allowed to implement the trait and whether callers need `dyn Trait`. Those two answers shape the trait more than its method list.

## When to Use

- Designing a new trait or changing an existing one.
- `E0117`: only traits defined in the current crate can be implemented for types defined outside of the crate.
- `E0119`: conflicting implementations of trait.
- `E0038`: the trait cannot be made into an object.
- `E0034`: multiple applicable items in scope; `E0046`: not all trait items implemented.
- Choosing sealed traits, extension traits, blanket impls, or supertraits.

## Rules

1. **Keep traits small and cohesive.** One responsibility per trait; compose with supertraits when needed.
2. **Know who owns the impl.** You may implement a trait for a type if the trait or the type is local to your crate (orphan rule). Wrap foreign types in a local newtype when you need a foreign trait on a foreign type.
3. **Use extension traits to add methods to foreign types** without violating the orphan rule.
4. **Seal a trait when downstream crates must not implement it.** Sealing lets you add methods later without a breaking change.
5. **Check dyn compatibility before promising trait objects.** Methods that return `Self`, are generic, or have no receiver generally prevent `dyn Trait`.
6. **Add blanket impls sparingly.** A blanket impl claims every type that matches it and blocks later specific impls (`E0119`).
7. **Prefer default methods for optional behaviour**, but do not put logic in defaults that implementors must override to be correct.
8. **Document trait contracts** (invariants, panic behaviour, expected complexity) in rustdoc; the type system cannot express most of them.

## Orphan rule and coherence

```rust
use std::fmt;

// E0117: Display and Vec are both foreign.
// impl fmt::Display for Vec<i32> { ... }

// Fixed: local newtype wrapper.
struct Csv(Vec<i32>);

impl fmt::Display for Csv {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let parts: Vec<String> = self.0.iter().map(i32::to_string).collect();
        f.write_str(&parts.join(","))
    }
}
```

```rust
trait Describe { fn describe(&self) -> String; }

// Blanket impl covers every type...
impl<T: std::fmt::Debug> Describe for T {
    fn describe(&self) -> String { format!("{self:?}") }
}

// ...so this overlaps: E0119: conflicting implementations of trait `Describe` for type `u8`.
// impl Describe for u8 {
//     fn describe(&self) -> String { String::from("byte") }
// }
```

If some types need custom behaviour, do not write the blanket impl; implement the trait for each type, or use a different trait for the default behaviour.

## Extension traits

```rust
pub trait StrExt {
    fn is_blank(&self) -> bool;
}

impl StrExt for str {
    fn is_blank(&self) -> bool { self.trim().is_empty() }
}

fn demo() {
    assert!("   ".is_blank()); // requires `use crate::StrExt;` in the caller's scope
}
```

Name extension traits with an `Ext` suffix and document that callers must import them.

## Sealed traits

```rust
mod private {
    pub trait Sealed {}
}

/// Implemented only by types in this crate.
pub trait Unit: private::Sealed {
    fn symbol(&self) -> &'static str;
}

pub struct Meters(pub f64);
impl private::Sealed for Meters {}
impl Unit for Meters {
    fn symbol(&self) -> &'static str { "m" }
}
```

Downstream crates can use `Unit` and call its methods, but cannot implement it because they cannot name `private::Sealed`. You can later add methods with defaults to `Unit` without breaking external impls, because there are none.

## Dyn compatibility (object safety)

A trait can be used as `dyn Trait` only if every method is dispatchable through a vtable. Common reasons for `E0038`:

- A method returns `Self` by value (unless it is excluded with `where Self: Sized`).
- A method has generic type parameters.
- The trait requires `Self: Sized` as a supertrait.
- An associated constant (in current stable Rust).
- `async fn` in traits makes the trait not dyn compatible on stable Rust.

```rust
trait Shape {
    fn area(&self) -> f64;
    fn boxed_clone(&self) -> Box<dyn Shape> where Self: Sized; // excluded from the vtable
    // fn name<T>(&self, _t: T) {}                             // generic: would break dyn
}
```

The generic method above makes `Shape` not dyn compatible. Remove it, make it non-generic, or mark it `where Self: Sized` if callers of the trait object never need it.

```rust
trait Shape2 {
    fn area(&self) -> f64;
    fn name<T>(&self, _t: T) where Self: Sized {} // OK for dyn Shape2
}

fn total(shapes: &[Box<dyn Shape2>]) -> f64 {
    shapes.iter().map(|s| s.area()).sum()
}
```

Use `dyn Trait` for heterogeneous collections and to reduce monomorphization; use generics when static dispatch and inlining matter or when the trait is not dyn compatible. More detail: [references/dyn-compatibility-and-dispatch.md](references/dyn-compatibility-and-dispatch.md).

## Supertraits and ambiguity

```rust
trait A { fn m(&self) -> u8 { 1 } }
trait B { fn m(&self) -> u8 { 2 } }
struct S;
impl A for S {}
impl B for S {}

fn demo(s: &S) {
    // let _ = s.m(); // E0034: multiple applicable items in scope
    let _ = A::m(s);  // disambiguate with fully qualified syntax
    let _ = B::m(s);
}
```

Avoid giving unrelated traits the same method names when both are likely to be in scope.

## Associated functions without a receiver

```rust
trait Make { fn make() -> Self; }
struct S;
impl Make for S { fn make() -> Self { S } }

fn demo() {
    let _ = S::make();
    // let _ = Make::make(); // E0790: cannot call associated function on trait without specifying the corresponding impl type
    let _ = <S as Make>::make();
}
```

## Evolving traits and semver

- Adding a method without a default to a public trait is a breaking change for implementors.
- Adding a default method can break callers through ambiguity (`E0034`) if the name collides with another trait in scope.
- Adding a supertrait can break existing implementations.
- Sealed traits give you room to evolve without these breaks for downstream impls.

Details: [references/coherence-orphan-and-sealing.md](references/coherence-orphan-and-sealing.md).

## Anti-patterns

- Large "god traits" that force implementors to stub methods with `todo!()` or `unimplemented!()`.
- Blanket impls added for convenience that later block needed specific impls.
- Newtype wrappers that forget to forward useful traits (`Debug`, `Clone`, `PartialEq`).
- Promising `dyn Trait` in docs while the trait has generic or `Self`-returning methods.
- Using trait objects where an enum of known variants is simpler and exhaustive.
- Relying on method-resolution order instead of clear names.

## Stop Rules

- Stop and ask before changing a public trait in a library (adding required methods, supertraits, or removing sealing), because it can be a semver break.
- If coherence prevents a desired impl, propose a newtype or a different trait rather than using unstable features.
- If a design needs specialization, say so; specialization is not stable, so offer an alternative.

## Verification Checklist

- [ ] Ownership of each impl respects the orphan rule
- [ ] No overlapping impls; blanket impls justified
- [ ] Sealing applied where downstream impls must be prevented
- [ ] Dyn compatibility checked if trait objects are part of the API
- [ ] Public trait changes reviewed for semver impact
- [ ] `cargo check --all-targets` and `cargo test` pass
- [ ] `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps` passes

## References

- [references/coherence-orphan-and-sealing.md](references/coherence-orphan-and-sealing.md): orphan rule, overlap, blanket impls, newtypes, extension traits, sealing, and semver.
- [references/dyn-compatibility-and-dispatch.md](references/dyn-compatibility-and-dispatch.md): dyn compatibility rules, static vs dynamic dispatch, and enum alternatives.
