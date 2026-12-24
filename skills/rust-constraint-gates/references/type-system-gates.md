# Type-System Gates

Type-system gates make invalid states impossible to construct rather than detecting them later. They are checked by `rustc` on every build and cannot be silenced with `#[allow]`.

## Validated newtypes

Wrap a primitive and make the field private, so the only way to get one is a constructor that validates.

```rust
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Port(u16);

impl Port {
    pub fn new(raw: u16) -> Option<Port> {
        if raw == 0 { None } else { Some(Port(raw)) }
    }
    pub fn get(self) -> u16 { self.0 }
}
```

- Outside the defining module, `Port(0)` fails with `error[E0423]: cannot initialize a tuple struct which contains private fields`.
- Return `Result<Self, E>` instead of `Option` when callers need to know why validation failed.
- Implement `TryFrom` for parsing boundaries; avoid a public `From<u16>` that skips validation.

## Private fields with validated constructors

For structs with invariants across fields (e.g. `start <= end`), keep every field private and expose getters. A struct literal from outside the module fails with `error[E0451]: field `x` of struct `Y` is private`.

Watch out: privacy is module-scoped. Code in the same module (including child modules) can still build invalid values, so keep the defining module small.

## Typestates

Encode lifecycle state in a type parameter with marker types, and implement operations only for the states where they are legal.

```rust
use std::marker::PhantomData;

pub struct Draft;
pub struct Submitted;

pub struct Order<S> {
    id: u32,
    _state: PhantomData<S>,
}

impl Order<Draft> {
    pub fn submit(self) -> Result<Order<Submitted>, Order<Draft>> { /* ... */ }
}

impl Order<Submitted> {
    pub fn ship(self) -> u32 { self.id }
}
```

- `draft.ship()` fails: no method `ship` for `Order<Draft>`.
- Building `Order<Submitted>` directly fails with `E0451` because the fields are private.
- Transitions consume `self`, so the old state cannot be reused.
- Cost: generic signatures spread through APIs. Use typestates for protocols where ordering bugs matter (connections, transactions, builders with required fields).

## Sealed traits

Allow downstream crates to use a trait but not implement it.

```rust
mod sealed {
    pub trait Sealed {}
}

pub trait ShippingPolicy: sealed::Sealed {
    fn name(&self) -> &'static str;
}
```

`sealed` is a private module, so external crates cannot name `Sealed`. A foreign impl fails with `E0277` and a note that the trait is sealed. Use it when adding implementations later must not be a breaking change, or when implementations must uphold invariants the crate relies on.

## `#[must_use]`

Marks types or functions whose result should not be ignored: builders, guards, `Result`-like outcomes. Dropping the value warns via `unused_must_use`; set `unused_must_use = "deny"` to make it a gate. `#[must_use(message = "...")]` on stable explains why.

## `#[non_exhaustive]`

On public enums and structs, forces downstream crates to include a wildcard arm or use constructors, so adding variants or fields later is not a breaking change. It is a forward-compatibility gate rather than a correctness gate: downstream matches must handle unknown cases.

## Semver caution

Changing a public field to private, sealing a public trait, adding `#[non_exhaustive]` to an existing type, or replacing a primitive parameter with a newtype are breaking changes for a published library. Propose them, explain the impact, and let the user decide; for internal crates, note the migration.
