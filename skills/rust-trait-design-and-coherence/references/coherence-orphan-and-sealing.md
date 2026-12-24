# Coherence, the Orphan Rule, and Sealing

## Orphan rule (E0117)

An `impl Trait for Type` is allowed only if at least one of `Trait` or `Type` is defined in the current crate. There are extra restrictions for uncovered type parameters: a foreign type wrapped around a local type, such as `Vec<Local>`, is treated differently from `Vec<Foreign>`, and references such as `&Local` count as local in some positions. When in doubt, compile and read the diagnostic.

```rust
// E0117: only traits defined in the current crate can be implemented for types
// defined outside of the crate.
// impl std::fmt::Display for Vec<i32> { ... }
```

### Newtype workaround

```rust
struct Wrapper(Vec<i32>);

impl std::fmt::Display for Wrapper {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{:?}", self.0)
    }
}
```

A newtype is a distinct type, so callers must wrap and unwrap. Implement `From` conversions and forward the traits callers need.

## Coherence and overlap (E0119)

Coherence guarantees that at most one impl applies to any given trait and type. Overlap is rejected even if the bodies are identical.

```rust
trait T { fn t(&self); }
impl<X> T for X { fn t(&self) {} }
// impl T for u8 { fn t(&self) {} } // E0119: conflicting implementations of trait `T` for type `u8`
```

### Blanket impl guidance

- Write a blanket impl only if you own the trait and are sure no specific impl will ever be needed for a covered type.
- Once published, a blanket impl cannot be removed or narrowed without breaking downstream code that relied on it, and specific impls cannot be added for covered types.
- If you need a default plus exceptions, consider a macro that generates impls for a known list of types.

## Extension traits

An extension trait is a local trait implemented for a foreign type. It adds methods without touching the foreign type's definition.

```rust
pub trait IteratorExt: Iterator {
    fn count_where<P: FnMut(&Self::Item) -> bool>(self, mut pred: P) -> usize
    where
        Self: Sized,
    {
        self.filter(|x| pred(x)).count()
    }
}

impl<I: Iterator> IteratorExt for I {}
```

Rules:

- Give extension traits an `Ext` suffix.
- Keep them in a dedicated module and re-export them from a prelude if they are widely used.
- Document that the trait must be in scope.

## Sealed traits

```rust
mod private {
    pub trait Sealed {}
}

pub trait Checksum: private::Sealed {
    fn checksum(&self) -> u32;
}
```

- The sealing trait is public inside a private module, so downstream crates cannot implement it.
- Downstream crates can still call `Checksum` methods and write bounds such as `T: Checksum`.
- Sealing is a design signal: "this crate controls the set of implementations".

## Supertraits

```rust
trait Named { fn name(&self) -> &str; }
trait Logged: Named { fn log(&self) { println!("{}", self.name()); } }
```

A supertrait bound means every implementor of `Logged` must also implement `Named`. Adding a supertrait to a public trait is a breaking change for existing implementors.

## Semver checklist for traits

| Change | Impact |
|---|---|
| Add a required method | Breaking for implementors |
| Add a method with a default | Usually non-breaking, but may cause ambiguity (`E0034`) |
| Add a supertrait | Breaking for implementors |
| Remove or rename an item | Breaking |
| Seal a previously open trait | Breaking for downstream implementors |
| Unseal a sealed trait | Usually non-breaking, but commits you to supporting external impls |
| Make a dyn-compatible trait not dyn compatible | Breaking for users of `dyn Trait` |
