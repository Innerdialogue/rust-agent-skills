---
name: rust-typestate-and-newtypes
description: Encode invariants in Rust's type system with typestate and newtypes - model state machines so invalid transitions fail to compile (PhantomData marker states, consuming transitions), wrap validated inputs and domain units in zero-cost newtypes built through TryFrom or smart constructors, and use NonZero* types for niche-optimized non-zero values. Use when invalid states or units are currently checked at runtime, when boolean or Option flags track lifecycle state, when a function accepts raw primitives that are easy to mix up, or when designing APIs where misuse should be a compile error.
---

# Rust Typestate and Newtypes

## Overview

Typestate moves lifecycle rules into the type system: each state is a distinct type, and operations exist only on the states where they are valid. Newtypes wrap a primitive or string so that validation happens once, at construction, and different concepts cannot be mixed by accident. Both cost nothing at runtime when written as tuple structs or `PhantomData` markers.

**Core principle:** make invalid values unrepresentable, and make invalid transitions uncompilable, where the cost in API complexity is justified.

## When to Use

- Runtime checks such as "must be connected before sending" or "must be open before writing" that callers can forget.
- Flags like `is_open: bool` or several `Option` fields that encode a lifecycle.
- Functions taking several parameters of the same primitive type (`fn transfer(from: u64, to: u64, amount: u64)`) where mixing them up compiles.
- Units (metres vs feet, milliseconds vs seconds) or validated strings (emails, identifiers) passed as raw primitives.
- Values that cannot be zero and would benefit from `Option` niche optimization.

**When NOT to use:** the state is only known at runtime from external input and transitions are data-driven; an enum with explicit runtime checks may be clearer. Do not add typestate to trivial code with one or two states and no misuse risk.

## Rules

1. **Validate once, at the boundary.** Construct a newtype through `TryFrom` or a constructor that returns `Result`; after that, code can trust the invariant.
2. **Keep the inner field private.** A public field lets callers bypass validation.
3. **Make transitions consume `self`** in typestate APIs so the old state cannot be reused.
4. **Implement shared behaviour on `impl<S> Type<S>`** and state-specific behaviour on `impl Type<SpecificState>`.
5. **Use `PhantomData<S>`** for marker state types so the state carries no runtime data.
6. **Derive only what makes sense.** Deriving `Default` or a public `From<Raw>` can bypass validation.
7. **Use `NonZeroU32` and friends** for non-zero integers; `Option<NonZeroU32>` is the same size as `u32`.
8. **Keep error types meaningful**: a validation error should say which rule failed.

## Newtypes

```rust
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Port(u16);

#[derive(Debug, PartialEq, Eq)]
pub struct PortError;

impl TryFrom<u16> for Port {
    type Error = PortError;
    fn try_from(value: u16) -> Result<Self, Self::Error> {
        if value == 0 { Err(PortError) } else { Ok(Port(value)) }
    }
}

impl Port {
    pub fn get(self) -> u16 { self.0 }
}
```

Distinct units cannot be mixed:

```rust
#[derive(Debug, Clone, Copy, PartialEq, PartialOrd)]
pub struct Meters(pub f64);

#[derive(Debug, Clone, Copy, PartialEq, PartialOrd)]
pub struct Seconds(pub f64);

pub fn speed(distance: Meters, time: Seconds) -> f64 {
    distance.0 / time.0
}

// speed(Seconds(2.0), Meters(4.0)); // E0308: mismatched types
```

Public tuple fields are acceptable for unit wrappers that have no extra invariant; keep them private when there is one.

### NonZero types

```rust
use std::num::NonZeroU32;

pub fn divide(a: u32, b: NonZeroU32) -> u32 {
    a / b.get()
}

const _: () = assert!(size_of::<Option<NonZeroU32>>() == size_of::<u32>());
```

`NonZeroU32::new(x)` returns `Option<NonZeroU32>`, so the zero check happens at construction.

## Typestate

```rust
use std::marker::PhantomData;

pub struct Disconnected;
pub struct Connected;

pub struct Connection<S> {
    address: String,
    _state: PhantomData<S>,
}

impl Connection<Disconnected> {
    pub fn new(address: impl Into<String>) -> Self {
        Connection { address: address.into(), _state: PhantomData }
    }

    pub fn connect(self) -> Connection<Connected> {
        // perform the connection here
        Connection { address: self.address, _state: PhantomData }
    }
}

impl Connection<Connected> {
    pub fn send(&self, message: &str) {
        println!("{}: {message}", self.address);
    }

    pub fn disconnect(self) -> Connection<Disconnected> {
        Connection { address: self.address, _state: PhantomData }
    }
}
```

`Connection::<Disconnected>::new("x").send("hi")` fails with `E0599` (no method named `send`), because `send` exists only for `Connected`.

### Transitions that can fail

Return the old state with the error so the caller can retry or clean up:

```rust
use std::marker::PhantomData;

pub struct Disconnected;
pub struct Connected;
pub struct Connection<S> { address: String, _state: PhantomData<S> }

pub struct ConnectError<S> {
    pub connection: Connection<S>,
    pub reason: String,
}

impl Connection<Disconnected> {
    pub fn try_connect(self) -> Result<Connection<Connected>, ConnectError<Disconnected>> {
        if self.address.is_empty() {
            return Err(ConnectError { connection: self, reason: String::from("empty address") });
        }
        Ok(Connection { address: self.address, _state: PhantomData })
    }
}
```

### Variance and drop checking

`PhantomData<S>` makes the wrapper covariant in `S` and behave as if it owns an `S` for drop checking. If a marker should not imply ownership, other forms exist (`PhantomData<fn() -> S>`), but plain `PhantomData<S>` is fine for simple marker enums that are never dropped specially.

Details: [references/typestate-patterns.md](references/typestate-patterns.md) and [references/newtype-validation.md](references/newtype-validation.md).

## Typestate vs enum

| Question | Typestate | Enum |
|---|---|---|
| State known at compile time along a control-flow path? | Yes | Not required |
| State stored in collections with mixed states? | Awkward (different types) | Natural |
| State driven by runtime input or persisted data? | Awkward | Natural |
| Misuse should be a compile error? | Yes | Runtime check |
| Number of states large? | Many types and impls | One enum |

A common compromise: typestate for builders and protocol handles, enums for domain state machines.

## Anti-patterns

- Public inner fields or public unchecked constructors on validated newtypes.
- Deriving `Default` for a type whose default would be invalid.
- Transitions that take `&mut self` and mutate a runtime flag, which gives up compile-time checking.
- Typestate for states that are decided at runtime, producing many conversions and downcasts.
- Newtypes for every primitive with no invariant or unit meaning.
- Using `unsafe` to construct a validated type without checking.

## Stop Rules

- Stop and ask before changing public types in a library to newtypes or typestate; that is a breaking API change.
- If deserialization (for example via a serialization framework) must construct the type, make sure it goes through validation rather than constructing fields directly.
- If the state machine has transitions that depend on external events and must be stored heterogeneously, propose an enum design instead.

## Verification Checklist

- [ ] Invariants validated at construction; inner fields private
- [ ] Invalid transitions fail to compile (checked with a `compile_fail` doctest where useful)
- [ ] Transitions consume `self` where reuse would be invalid
- [ ] Failable transitions return the previous state or a clear error
- [ ] No derived impls that bypass validation
- [ ] `cargo check --all-targets` and `cargo test` pass, including doctests

## References

- [references/typestate-patterns.md](references/typestate-patterns.md): builders, protocol states, failable transitions, and compile_fail doctests.
- [references/newtype-validation.md](references/newtype-validation.md): validated newtypes, units, conversions, derives, and NonZero types.
