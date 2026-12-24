---
name: rust-public-api-design
description: "Use when designing, adding, or reviewing the public API of a Rust library — choosing flexible parameter and return types (impl AsRef, impl Into, borrowed vs owned), builders (typestate vs runtime-validated, Default + chaining), #[must_use] with reasons, #[non_exhaustive] on public structs, enums, and variants, sealed traits, standard trait impls (Debug, Clone, PartialEq, Eq, Hash, Default, Display, Error, Send/Sync assertions), newtypes over primitives, and clean public error types."
---

# Rust Public API Design

## Overview

A public API is a long-term contract. In Rust, many design choices also decide future SemVer freedom: a public struct with all-public fields cannot gain a field without breaking callers; an unsealed public trait cannot gain methods safely; a missing `Debug` impl can be added later, but its absence forces users into workarounds from day one. Good APIs are flexible at the input, precise at the output, hard to misuse, and leave room to evolve.

This skill covers the design of the surface. SemVer classification of changes is in `rust-semver-and-breaking-changes`; module layout and re-exports in `rust-module-visibility-and-reexports`.

## When to Use (and When Not To)

**Use when:**

- Creating a new library crate or adding public items (types, functions, traits, builders, errors).
- Reviewing a public API before release or before stabilising at 1.0.
- An API takes overly specific types (`&String`, `&Vec<T>`, `&PathBuf`), exposes raw primitives where domain types belong, or leaks internal/dependency types.
- Users report misuse: ignored `Result`s, invalid builder states, unintended trait implementations.

**When NOT to use:**

- Purely internal refactoring that does not change public items (use `rust-safe-refactor`).
- Deprecating and migrating existing public items (use `rust-deprecation-migration`).
- Deciding whether a change is breaking (use `rust-semver-and-breaking-changes`).

## Core Rules

1. **Accept broadly, return precisely.** Parameters use the most general borrowed form that works (`&str`, `&[T]`, `impl AsRef<Path>`, `impl Into<String>` when ownership is taken). Return concrete types callers can rely on.
2. **Borrow in, unless you store.** Take references when the function only reads; take ownership (or `impl Into<T>`) when the value is stored.
3. **Return borrows tied to inputs** when the result is a view; return owned values when the result is newly computed.
4. **Make misuse hard.** Newtypes instead of bare primitives, `#[must_use]` on types and pure functions, builders that cannot build invalid states, sealed traits where downstream impls would constrain evolution.
5. **Leave room to evolve.** `#[non_exhaustive]` on public structs with public fields, public enums, and enum variants with public fields that may grow. Constructors or builders instead of public struct literals.
6. **Implement standard traits eagerly** when they make sense: `Debug` almost always; `Clone`, `PartialEq`/`Eq`, `Hash`, `Default`, `Display` where meaningful. Adding impls later is usually non-breaking, but absence is friction now.
7. **Errors are typed, documented, and implement `std::error::Error`.** Use enums for distinct failure causes; keep variants `#[non_exhaustive]` when they may grow; do not expose dependency error types unless intentional.
8. **Do not leak private dependencies** in public signatures (a dependency type in public API ties your SemVer to theirs).

## Workflow

### Phase 1: Inventory the surface

1. List public items: `cargo doc --no-deps` and read the generated docs, or `cargo public-api` if installed (optional; report `Not run` otherwise).
2. For each public function, record parameter and return types; for each public type, record derives, constructors, and whether fields are public.
3. Note the crate's stability (`0.x` vs `1.x`) — pre-1.0 crates can change more freely but should still adopt evolvable shapes early.

### Phase 2: Parameter and return types

```rust
// Before: overly specific, forces allocations and conversions
pub fn load_config(path: &PathBuf) -> Config { /* ... */ Config }
pub fn set_name(name: &String) { /* ... */ }
pub fn merge(items: &Vec<u32>) -> Vec<u32> { items.clone() }
```

```rust
use std::path::Path;

// After: accept anything path-like, string-like, or slice-like
pub fn load_config(path: impl AsRef<Path>) -> Config {
    let _path = path.as_ref();
    Config
}

pub fn set_name(name: &str) {
    let _ = name;
}

pub fn merge(items: &[u32]) -> Vec<u32> {
    items.to_vec()
}

pub struct Config;
```

Guidance:

| Need | Prefer | Avoid |
|------|--------|-------|
| Read a string | `&str` | `&String` |
| Read a slice | `&[T]` | `&Vec<T>` |
| Read a path | `impl AsRef<Path>` (or `&Path`) | `&PathBuf`, `&str` for paths |
| Store an owned string | `impl Into<String>` | `&str` then `.to_string()` at every call site (acceptable, but less convenient) |
| Iterate without storing | `impl IntoIterator<Item = T>` | `&Vec<T>` |
| Optional callback | `impl FnMut(...) ` generic, or `&mut dyn FnMut` if monomorphisation cost matters | boxed trait objects by default |

Tradeoffs:

- `impl Trait` in argument position is generic: convenient, but increases monomorphisation and hides the concrete type in docs somewhat. For very hot generic-heavy APIs, a concrete borrowed type can compile faster.
- `impl Into<T>` accepts more inputs but can make type inference worse and prevents some method-resolution conveniences. Use it when the function takes ownership.
- Avoid `impl Trait` in public argument position when you need callers to specify turbofish type parameters for that argument.

Returns:

```rust
pub struct Document {
    title: String,
    body: String,
}

impl Document {
    // Borrowed view tied to &self: no allocation
    pub fn title(&self) -> &str {
        &self.title
    }

    // Owned, newly computed result
    pub fn summary(&self, max_chars: usize) -> String {
        self.body.chars().take(max_chars).collect()
    }

    // Iterator instead of allocating a collection
    pub fn words(&self) -> impl Iterator<Item = &str> + '_ {
        self.body.split_whitespace()
    }
}
```

- Prefer returning iterators (`impl Iterator`) over allocating `Vec`s when callers may not need a collection.
- In Rust 2024, `impl Trait` in return position captures all in-scope generic and lifetime parameters by default; use `+ use<...>` to control captured lifetimes when needed.
- Avoid returning `&Option<T>` or `&Vec<T>`; return `Option<&T>` and `&[T]`.

### Phase 3: Builders

**Runtime-validated builder with `Default` and chaining** — simple, flexible, good default:

```rust
use std::time::Duration;

#[derive(Debug, Clone)]
pub struct Client {
    endpoint: String,
    timeout: Duration,
    retries: u32,
}

#[derive(Debug, Clone, Default)]
pub struct ClientBuilder {
    endpoint: Option<String>,
    timeout: Option<Duration>,
    retries: Option<u32>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
#[non_exhaustive]
pub enum BuildError {
    MissingEndpoint,
}

impl std::fmt::Display for BuildError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            BuildError::MissingEndpoint => f.write_str("endpoint is required"),
        }
    }
}

impl std::error::Error for BuildError {}

impl ClientBuilder {
    pub fn new() -> Self {
        Self::default()
    }

    #[must_use]
    pub fn endpoint(mut self, endpoint: impl Into<String>) -> Self {
        self.endpoint = Some(endpoint.into());
        self
    }

    #[must_use]
    pub fn timeout(mut self, timeout: Duration) -> Self {
        self.timeout = Some(timeout);
        self
    }

    #[must_use]
    pub fn retries(mut self, retries: u32) -> Self {
        self.retries = Some(retries);
        self
    }

    pub fn build(self) -> Result<Client, BuildError> {
        Ok(Client {
            endpoint: self.endpoint.ok_or(BuildError::MissingEndpoint)?,
            timeout: self.timeout.unwrap_or(Duration::from_secs(30)),
            retries: self.retries.unwrap_or(3),
        })
    }
}
```

**Typestate builder** — required fields enforced at compile time; more types, no runtime "missing field" error:

```rust
use std::marker::PhantomData;

pub struct Missing;
pub struct Present;

#[derive(Debug)]
pub struct RequestBuilder<U> {
    url: Option<String>,
    method: String,
    _state: PhantomData<U>,
}

impl RequestBuilder<Missing> {
    pub fn new() -> Self {
        Self { url: None, method: "GET".into(), _state: PhantomData }
    }

    #[must_use]
    pub fn url(self, url: impl Into<String>) -> RequestBuilder<Present> {
        RequestBuilder { url: Some(url.into()), method: self.method, _state: PhantomData }
    }
}

impl Default for RequestBuilder<Missing> {
    fn default() -> Self {
        Self::new()
    }
}

impl RequestBuilder<Present> {
    #[must_use]
    pub fn method(mut self, method: impl Into<String>) -> Self {
        self.method = method.into();
        self
    }

    pub fn build(self) -> Request {
        Request { url: self.url.expect("Present state guarantees url"), method: self.method }
    }
}

#[derive(Debug)]
pub struct Request {
    pub url: String,
    pub method: String,
}
```

| Criterion | Runtime-validated | Typestate |
|-----------|-------------------|-----------|
| Required fields checked | At `build()`, returns `Result` | At compile time; `build()` only exists in the complete state |
| Storing builders in structs/collections | Easy (one type) | Harder (state is part of the type) |
| Conditional/loop-driven configuration | Easy | Awkward |
| Implementation size | Small | Larger; one impl block per state |
| Error messages | Runtime error text | Compiler error (can be verbose) |

Use typestate when invalid states are costly and configuration is linear; otherwise use runtime validation. More patterns: `references/builders-and-sealed-traits.md`.

### Phase 4: `#[must_use]`

- All public `Result`-returning functions already warn on ignore via `Result`'s own `#[must_use]`.
- Add `#[must_use]` to types whose values are meaningless if dropped (guards, builders, futures-like handles) and to pure functions whose return value is the whole point.
- Give a reason when the mistake is not obvious:

```rust
#[must_use = "returns a new string; the original is not modified"]
pub fn normalized(input: &str) -> String {
    input.trim().to_lowercase()
}

#[must_use = "dropping the guard releases the lock immediately"]
pub struct LockGuard<'a> {
    _marker: std::marker::PhantomData<&'a ()>,
}
```

### Phase 5: `#[non_exhaustive]`

```rust
// Before: adding a field or variant later is breaking
pub struct Options {
    pub retries: u32,
}

pub enum Mode {
    Fast,
    Safe,
}
```

```rust
// After: room to grow
#[non_exhaustive]
#[derive(Debug, Clone, Default)]
pub struct Options {
    pub retries: u32,
}

impl Options {
    pub fn new() -> Self {
        Self::default()
    }

    #[must_use]
    pub fn retries(mut self, retries: u32) -> Self {
        self.retries = retries;
        self
    }
}

#[non_exhaustive]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Mode {
    Fast,
    Safe,
    #[non_exhaustive]
    Custom { level: u8 },
}
```

Effects (outside the defining crate):

| Item marked `#[non_exhaustive]` | Downstream cannot | Future addition that stays non-breaking |
|----------------------------------|-------------------|------------------------------------------|
| Struct | Construct with a struct literal or functional update | Add public fields |
| Enum | Match without a wildcard arm | Add variants |
| Enum struct-variant | Construct or match without `..` | Add fields to that variant |

Provide constructors, builders, or `Default` so downstream users can still create values. Do not mark types `#[non_exhaustive]` when exhaustive matching is part of the contract (e.g. a fixed protocol enum) — document that choice.

### Phase 6: Sealed traits

Seal a public trait when downstream crates should use it but not implement it, so you can add methods later.

```rust
mod private {
    pub trait Sealed {}
}

/// Conversion into a wire format. Implemented by this crate only.
pub trait WireEncode: private::Sealed {
    fn encode_to_wire(&self) -> Vec<u8>;
}

impl private::Sealed for u32 {}

impl WireEncode for u32 {
    fn encode_to_wire(&self) -> Vec<u8> {
        self.to_le_bytes().to_vec()
    }
}
```

- The `private` module is not reachable from outside, so external crates cannot name `Sealed` and cannot implement the trait.
- Document that the trait is sealed.
- Do not seal traits that are extension points by design (plugin traits).

### Phase 7: Standard traits and auto-trait assertions

```rust
#[derive(Debug, Clone, PartialEq, Eq, Hash, Default)]
pub struct UserId(u64);

impl UserId {
    pub const fn new(raw: u64) -> Self {
        Self(raw)
    }

    pub const fn get(self) -> u64 {
        self.0
    }
}

impl std::fmt::Display for UserId {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "user:{}", self.0)
    }
}

// Compile-time assertions: fail the build if auto traits are lost.
const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<UserId>();
};
```

- `Debug`: implement for every public type unless it would expose secrets; for secrets, implement a redacting `Debug`.
- `Clone`: if cheap or expected; document expensive clones.
- `PartialEq`/`Eq`/`Hash`: for value-like types; keep `Hash` consistent with `Eq`.
- `Default`: only when a meaningful default exists.
- `Copy`: only for small, trivially copyable values; removing `Copy` later is breaking.
- `Send`/`Sync`: auto traits; adding a `Rc`, `RefCell`, raw pointer, or `*mut` field silently removes them — the assertion above catches that.
- Implement `From`/`TryFrom` rather than ad-hoc conversion methods; implement `AsRef`/`Borrow` where the type is a transparent wrapper.

### Phase 8: Newtypes and errors

```rust
// Before: positional primitives are easy to swap
pub fn transfer(from: u64, to: u64, amount: u64) -> Result<(), TransferError> {
    let _ = (from, to, amount);
    Ok(())
}
```

```rust
// After: newtypes make mix-ups a compile error
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct AccountId(u64);

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub struct MinorUnits(u64);

pub fn transfer(from: AccountId, to: AccountId, amount: MinorUnits) -> Result<(), TransferError> {
    let _ = (from, to, amount);
    Ok(())
}

#[derive(Debug, Clone, PartialEq, Eq)]
#[non_exhaustive]
pub enum TransferError {
    InsufficientFunds { available: MinorUnits, requested: MinorUnits },
    UnknownAccount(AccountId),
}

impl std::fmt::Display for TransferError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            TransferError::InsufficientFunds { available, requested } => {
                write!(f, "insufficient funds: available {}, requested {}", available.0, requested.0)
            }
            TransferError::UnknownAccount(id) => write!(f, "unknown account {}", id.0),
        }
    }
}

impl std::error::Error for TransferError {}
```

Error rules:

- Implement `Display` with a lowercase, concise message without trailing punctuation (a common Rust convention).
- Preserve sources with `#[source]` / `source()` when wrapping lower-level errors, but wrap dependency errors in your own type if the dependency is not part of your public API.
- Libraries: typed errors (manual or via a helper crate). Applications: aggregated error types are fine.
- Never use `String` or `Box<dyn Error>` as a library's public error type when callers need to distinguish causes.

Checklist: `references/public-api-checklist.md`.

### Phase 9: Verify

```sh
cargo check --all-targets
cargo test
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps
cargo clippy --all-targets
```

Review the rendered docs: signatures should read clearly, and feature-gated or sealed items should say so.

## Common Anti-patterns

| Anti-pattern | Why it hurts | Fix |
|--------------|--------------|-----|
| `&String`, `&Vec<T>`, `&PathBuf` parameters | Forces callers to own specific containers | `&str`, `&[T]`, `impl AsRef<Path>` |
| Returning `&Vec<T>` / `&Option<T>` | Leaks container choice | `&[T]`, `Option<&T>` |
| Public struct with all-public fields, no constructor | Adding a field is breaking | `#[non_exhaustive]` + constructor/builder |
| Public enum without `#[non_exhaustive]` that may grow | Adding a variant breaks matches | `#[non_exhaustive]` |
| Bare `bool` / `u64` parameters with unclear meaning | Easy to swap or misread at call sites | Newtypes or enums (`Mode::Fast`) |
| Builder that panics on missing required fields | Runtime crash instead of error | Return `Result` or use typestate |
| Public trait meant to be crate-only but unsealed | Cannot add methods later without breaking downstream impls | Seal it |
| Public error type is a dependency's error | Dependency major bump becomes your breaking change | Wrap in own error type |
| No `Debug` on public types | Users cannot log or assert easily | Derive or implement `Debug` |
| `#[must_use]` without reason on subtle cases | Warning does not explain the mistake | Add `= "reason"` |

## Stop Rules

Stop and ask the user (or report and wait) when:

- A redesign would change existing public signatures, trait sealing, or exhaustiveness of a published crate (breaking change; see `rust-semver-and-breaking-changes`).
- Choosing between typestate and runtime validation has user-facing ergonomics tradeoffs and no project convention exists.
- A dependency type is intentionally part of the public API (e.g. re-exporting `serde` traits) and the SemVer policy for that is unclear.
- Sealing a trait could break downstream implementations that exist today.
- The API must stay compatible with an MSRV that lacks a needed feature (e.g. `impl Trait` refinements): confirm the MSRV first.

## References

- [`references/public-api-checklist.md`](references/public-api-checklist.md) — item-by-item review checklist, parameter/return decision tables, standard trait matrix.
- [`references/builders-and-sealed-traits.md`](references/builders-and-sealed-traits.md) — builder patterns, typestate details, sealed trait variants, `non_exhaustive` effects.
