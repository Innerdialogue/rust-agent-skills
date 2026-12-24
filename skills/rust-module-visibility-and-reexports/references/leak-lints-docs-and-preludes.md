# Leak Lints, Doc Attributes, and Preludes

## 1. Lints that catch leaks

| Lint | Default level | Catches | Fix |
|------|---------------|---------|-----|
| `unreachable_pub` | allow | `pub` item that cannot be reached from outside the crate | Use `pub(crate)`/`pub(super)` or export it |
| `private_interfaces` | warn (rustc 1.85) | Public item exposes a more private type in its interface (return, argument, field) | Make the type public, or change the signature |
| `private_bounds` | warn (rustc 1.85) | Public item has a bound on a more private trait | Make the trait public, or seal deliberately with a public trait |
| `missing_docs` | allow | Public items without docs | Document the facade |

`private_interfaces` and `private_bounds` replaced the older `private_in_public` lint. They warn by default, so CI that treats warnings as errors (`-D warnings`) turns leaks into failures.

Enable in the crate root or workspace lints:

```rust
#![warn(unreachable_pub)]
```

```toml
# workspace Cargo.toml
[workspace.lints.rust]
unreachable_pub = "warn"
```

## 2. Leak patterns and fixes

**Private trait bound**

Before:

```rust
trait Sealed {}

pub fn run<T: Sealed>(_: T) {}   // private_bounds
```

After (sealed trait pattern with public trait, private supertrait):

```rust
mod private {
    pub trait Sealed {}
}

pub trait Plugin: private::Sealed {}

pub fn run<T: Plugin>(_: T) {}
```

The public `Plugin` trait is nameable, but downstream crates cannot implement it because `Sealed` is unreachable. Keep `private` hidden from docs if it must be `pub`:

```rust
#[doc(hidden)]
pub mod private {
    pub trait Sealed {}
}
```

**Private field type in public struct** is fine if the field is private; it becomes a leak only if the field is public:

```rust
struct Raw(u32);

pub struct Packet {
    raw: Raw,        // OK: private field
    // pub raw: Raw, // private_interfaces
}
```

**Dependency types in public API**

| Situation | Recommendation |
|-----------|----------------|
| Dependency is an implementation detail | Do not expose; return std types, owned wrappers, or `impl Trait` |
| Dependency type is core to the domain (for example a shared ecosystem type) | Expose intentionally, re-export it, document the version coupling |
| Dependency error type | Wrap in your own error enum with `#[source]`/`#[from]` internally |
| Trait from dependency implemented for your type | Public; users need that dependency version, so document it |

## 3. Doc attributes

| Attribute | Effect | Use |
|-----------|--------|-----|
| `#[doc(inline)]` | Show re-export contents in the current module | Facade re-exports of own items |
| `#[doc(no_inline)]` | Show re-export as a link | Re-exports from other crates |
| `#[doc(hidden)]` | Omit from rustdoc output | Macro support, compatibility shims |
| `#[doc(alias = "...")]` | Add search alias | Renamed items |

Intra-crate re-exports are inlined by default in rustdoc; cross-crate re-exports are linked by default. Use the attributes to override.

Hidden public items:

- Still public: downstream code can call them.
- Still SemVer surface: removing or changing them can break users.
- Mark them clearly in source comments as unstable implementation details, and name modules distinctively (`__private`, `__macro_support`).

## 4. Prelude design

| Question | If yes |
|----------|--------|
| Do users need multiple traits in scope for routine method calls? | A prelude of those traits helps |
| Would the prelude export types that commonly clash (`Error`, `Config`, `Result`)? | Leave types out |
| Is the crate usable without the prelude? | Required; otherwise redesign root exports |
| Does the prelude pull in dependency traits? | Only if users must call their methods, and document it |
| Is the crate small (few items)? | Skip the prelude |

Good prelude:

```rust
/// Traits that add methods to common types. Import with `use acme_core::prelude::*;`.
pub mod prelude {
    pub use crate::{Render, Validate};
}
```

Avoid:

```rust
pub mod prelude {
    pub use crate::*;          // exports everything, including future additions
    pub use std::io::*;        // surprises users with unrelated names
}
```

## 5. Verification checklist

- [ ] `cargo check` clean of `private_interfaces` / `private_bounds`.
- [ ] `unreachable_pub` enabled and clean.
- [ ] `cargo doc --no-deps` with warnings denied shows the intended root API.
- [ ] No dependency crate names appear in public signatures unless intentional and documented.
- [ ] Integration test imports only facade paths.
- [ ] Optional: `cargo public-api` diff against the last release shows only intended additions (`Not run` if not installed).
