# Builders, Sealed Traits, and non_exhaustive

Companion to [`../SKILL.md`](../SKILL.md).

## 1. Builder styles

### Owned chaining (consuming `self`)

```rust
#[derive(Debug, Default)]
pub struct QueryBuilder {
    table: String,
    limit: Option<usize>,
}

impl QueryBuilder {
    #[must_use]
    pub fn table(mut self, table: impl Into<String>) -> Self {
        self.table = table.into();
        self
    }

    #[must_use]
    pub fn limit(mut self, limit: usize) -> Self {
        self.limit = Some(limit);
        self
    }
}
```

Best for chained one-liners. Each call moves the builder, so conditional configuration needs reassignment (`b = b.limit(5)`).

### Mutable borrowing (`&mut self`)

```rust
#[derive(Debug, Default)]
pub struct QueryBuilder {
    limit: Option<usize>,
}

impl QueryBuilder {
    pub fn limit(&mut self, limit: usize) -> &mut Self {
        self.limit = Some(limit);
        self
    }
}
```

Best when configuration happens conditionally or in loops. Chaining and conditional calls mix naturally.

| Style | Chaining | Conditional config | Typical use |
|-------|----------|--------------------|-------------|
| `self -> Self` | Natural | Needs reassignment | Small configs, one-liners |
| `&mut self -> &mut Self` | Natural | Natural | Many optional settings, loops |

### Required fields

- Runtime: store required fields as `Option`; `build()` returns `Result<T, BuildError>` naming the missing field.
- Typestate: encode presence in type parameters; `build()` is implemented only for complete states.

## 2. Typestate details

- Use zero-sized marker types (`Missing`, `Present`) with `PhantomData`.
- Implement shared setters on `impl<S> Builder<S>`; implement state transitions on specific states.
- If there are several required fields, one type parameter per field keeps states independent but grows the type; alternatively use const generics or bit flags on nightly only — avoid for stable APIs.
- Typestate builders are hard to store in collections or struct fields because the state is part of the type; document this.
- Keep marker types out of the public API unless users must name them (e.g. in struct fields); if exposed, mark them clearly.

Multiple required fields example sketch:

```rust
use std::marker::PhantomData;

pub struct No;
pub struct Yes;

pub struct ServerBuilder<Host, Port> {
    host: Option<String>,
    port: Option<u16>,
    _m: PhantomData<(Host, Port)>,
}

impl ServerBuilder<No, No> {
    pub fn new() -> Self {
        Self { host: None, port: None, _m: PhantomData }
    }
}

impl Default for ServerBuilder<No, No> {
    fn default() -> Self {
        Self::new()
    }
}

impl<P> ServerBuilder<No, P> {
    pub fn host(self, host: impl Into<String>) -> ServerBuilder<Yes, P> {
        ServerBuilder { host: Some(host.into()), port: self.port, _m: PhantomData }
    }
}

impl<H> ServerBuilder<H, No> {
    pub fn port(self, port: u16) -> ServerBuilder<H, Yes> {
        ServerBuilder { host: self.host, port: Some(port), _m: PhantomData }
    }
}

impl ServerBuilder<Yes, Yes> {
    pub fn build(self) -> (String, u16) {
        (self.host.expect("host set"), self.port.expect("port set"))
    }
}
```

## 3. Sealed trait variants

### Private supertrait (standard)

```rust
mod private {
    pub trait Sealed {}
}

pub trait Checksum: private::Sealed {
    fn checksum(&self) -> u32;
}
```

### Sealed via public doc-hidden module

Sometimes the sealing trait must be reachable through a public path for technical reasons (e.g. used in public macros). Put it in a `#[doc(hidden)] pub mod` and document that it is not public API:

```rust
#[doc(hidden)]
pub mod __private {
    pub trait Sealed {}
}
```

Prefer the private-module form; `#[doc(hidden)]` items are still technically reachable.

### When not to seal

- Plugin or extension traits that downstream crates implement.
- Traits that exist mainly as bounds for generic user code and whose method set is final.

## 4. `#[non_exhaustive]` effects and mitigations

| Marked item | Downstream restriction | Provide instead |
|-------------|------------------------|-----------------|
| `pub struct` | No struct literal, no `..base` update syntax | Constructor, `Default`, builder, setters |
| `pub enum` | `match` needs `_` arm | Document that new variants may appear |
| Struct-like enum variant | Cannot construct; match needs `..` | Constructor function |
| Tuple-like enum variant fields | Cannot construct from outside; matching still binds fields unless variant is non-exhaustive | Constructor function |

Notes:

- `#[non_exhaustive]` has no effect inside the defining crate; internal literals still work and still break internally when fields are added (fine, same crate).
- Adding `#[non_exhaustive]` to an existing public item is itself breaking.
- Removing `#[non_exhaustive]` is not breaking.
- For structs where all fields are private, `#[non_exhaustive]` is unnecessary for construction (external literal construction is already impossible).

## 5. Newtype checklist

- [ ] Tuple newtype with private field; accessors `new` / `get` / `as_str` as appropriate.
- [ ] Validation in `TryFrom` or a fallible constructor if invariants exist.
- [ ] Derives chosen deliberately (`Copy` for small IDs).
- [ ] `Display` for user-facing identifiers.
- [ ] Units encoded in the type name (`Millis`, `Bytes`) when confusion is possible.
