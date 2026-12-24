---
name: rust-module-visibility-and-reexports
description: Control Rust module visibility and design a clean crate facade — choose pub, pub(crate), pub(super), pub(in path); re-export the public API at the crate root with pub use so callers write my_crate::Foo instead of deep internal paths; keep internal module layout out of the SemVer surface; fix unreachable_pub, private_interfaces, and private_bounds leaks of private types or dependencies; apply #[doc(inline)] and #[doc(hidden)]; decide whether a prelude module helps.
---

# Rust Module Visibility and Re-exports

## Overview

Visibility decides who can name an item. Re-exports decide where users name it. Together they define the crate's public surface, which is also its SemVer surface: every path a downstream crate can write is a path you must keep working. Keep items as private as possible, expose a deliberate facade at the crate root (or a few documented modules), and never let internal module structure or private dependencies leak into public signatures.

## When to Use (and When Not To)

Use this skill when:

- Organising modules in a library and deciding `pub` vs `pub(crate)` vs `pub(super)` vs `pub(in path)`.
- Users import from deep paths like `my_crate::internal::parser::ast::Node`.
- Compiler or rustc lints report `unreachable_pub`, `private_interfaces`, `private_bounds`, or "type `X` is more private than the item".
- A private dependency's type appears in a public function, field, or trait bound.
- Refactoring module layout without breaking downstream users.
- Deciding on `#[doc(inline)]`, `#[doc(hidden)]`, or a `prelude` module.

Do **not** use this skill for:

- Broader API shape questions such as builders, trait implementations, or `#[non_exhaustive]` (see `rust-public-api-design`).
- Full SemVer classification of a release (see `rust-semver-and-breaking-changes`).
- Workspace crate splitting (see `rust-workspace-layout`).

## Core Rules

1. **Private by default.** Start with no modifier. Widen only when a real caller outside the scope needs the item.
2. **Use the narrowest widening.** `pub(super)` for the parent module, `pub(crate)` for the crate, `pub(in path)` for a specific ancestor, `pub` only for the public API.
3. **`pub` inside a private module is not public API by itself.** It is visible only where the module is reachable, or through a `pub use` re-export. Note that a `pub(crate)` item cannot be re-exported as `pub` (E0364), so facade items must be `pub` even inside private modules. Use `pub(crate)` for internals that are never re-exported.
4. **Facade at the root.** Re-export public types with `pub use` so users write `my_crate::Node`, not `my_crate::parser::ast::Node`.
5. **Internal module paths are not API unless exported.** Keep internal modules private; if a public module groups items, make it a deliberate, documented part of the API.
6. **Public signatures use public types only.** No private types, no `pub(crate)` types, and no types from dependencies you do not intend to expose.
7. **`#[doc(hidden)]` hides from docs, not from the compiler.** Hidden public items remain callable and remain SemVer surface.
8. **Enable leak lints.** `unreachable_pub` (allow by default; enable it) and `private_interfaces` / `private_bounds` (warn by default on current stable) catch most mistakes.

## Workflow

### Step 1: Map the intended public API

List what downstream users should be able to name: types, traits, functions, macros, and intentional public modules. Everything else is internal. Write the desired import style first:

```rust
use acme_core::{Config, ConfigError, Validate};
```

### Step 2: Tighten visibility bottom-up

Before:

```rust
mod parser {
    pub mod lexer {
        pub struct Token;          // pub, but lexer is private: unreachable from outside
        pub fn lex(_: &str) {}     // only used by parser
    }

    pub struct Ast;                // intended public

    pub fn parse(_: &str) -> Ast { // intended public
        lexer::lex("");
        Ast
    }
}
```

After:

```rust
mod parser {
    mod lexer {
        pub(super) struct Token;           // visible in parser only
        pub(super) fn lex(_: &str) {}
    }

    // `pub` items in a private module are reachable only through the re-export below.
    pub struct Ast;

    pub fn parse(_: &str) -> Ast {
        lexer::lex("");
        Ast
    }
}

pub use parser::{parse, Ast};
```

Visibility guide:

| Modifier | Visible to | Typical use |
|----------|------------|-------------|
| (none) | Current module and descendants | Default |
| `pub(super)` | Parent module and its descendants | Helpers shared with the parent |
| `pub(in crate::a::b)` | The named ancestor module | Subsystem-internal items across nested modules |
| `pub(crate)` | Whole crate | Cross-module internals |
| `pub` | Anywhere the item's path is reachable | Public API, including `pub use` targets |

`pub(in path)` must name an ancestor module of the item.

### Step 3: Build the facade

```rust
// src/lib.rs
mod config;
mod error;
mod validate;

pub use config::Config;
pub use error::ConfigError;
pub use validate::Validate;

/// Optional grouping module kept deliberately public.
pub mod io {
    pub use crate::config::Loader;
}
```

- Keep `mod` declarations private; export items, not module trees.
- Group re-exports at the top or bottom of `lib.rs` so the facade is reviewable in one place.
- Re-export a dependency's type only if it is part of your contract; then the dependency's major version becomes part of your SemVer (see Step 5).

### Step 4: Keep layout refactorable

Because users import from the facade, internal modules can move:

Before (users depend on layout):

```rust
pub mod parser {
    pub mod ast {
        pub struct Node;
    }
}
// downstream: use acme_core::parser::ast::Node;
```

After (layout hidden behind facade):

```rust
mod parser;
mod ast;

pub use ast::Node;
// downstream: use acme_core::Node;
```

If old deep paths were already published, removing them is breaking. Keep compatibility re-exports, optionally deprecated:

```rust
#[deprecated(since = "0.4.0", note = "use `acme_core::Node`")]
#[doc(hidden)]
pub mod parser {
    pub mod ast {
        pub use crate::ast::Node;
    }
}
```

### Step 5: Prevent leaks in public signatures

Private type leak:

Before (error: type `Inner` is more private than the item `make`):

```rust
struct Inner;

pub fn make() -> Inner {
    Inner
}
```

After, either make the type public (if it is API):

```rust
pub struct Inner;

pub fn make() -> Inner {
    Inner
}
```

or keep it private and return a public wrapper:

```rust
struct Inner;

pub struct Handle {
    inner: Inner,
}

pub fn make() -> Handle {
    Handle { inner: Inner }
}
```

Private dependency leak. A dependency that is an implementation detail must not appear in public signatures, or your users inherit its versions and breaking changes:

Before:

```rust
// Cargo.toml: smallmap = "2" (intended as internal)
pub fn entries(cfg: &Config) -> smallmap::Iter<'_> {
    cfg.map.iter()
}
```

After:

```rust
pub fn entries(cfg: &Config) -> impl Iterator<Item = (&str, &str)> + '_ {
    cfg.map.iter().map(|(k, v)| (k.as_str(), v.as_str()))
}
```

If exposing a dependency type is intentional, re-export it explicitly and document it:

```rust
/// Re-exported so users can name the same version this crate uses.
pub use serde_like::Value;
```

Enable the lints in the crate root:

```rust
#![warn(unreachable_pub)]
#![deny(private_interfaces, private_bounds)] // optional: turn leak warnings into errors
```

### Step 6: Documentation attributes

- `#[doc(inline)]` on a `pub use` shows the re-exported item's contents inline in the current module's docs. Use for facade re-exports of your own items when the separate module page would confuse readers.
- `#[doc(no_inline)]` forces a re-export to appear as a link instead of inline (useful for re-exports from other crates).
- `#[doc(hidden)]` removes an item from rendered docs. Use for implementation details required to be `pub` (macro support items, compatibility shims). Hidden does not mean private.

```rust
#[doc(inline)]
pub use config::Config;

#[doc(hidden)]
pub mod __private {
    // used by exported macros; public but not API
}
```

### Step 7: Decide on a prelude

A `prelude` helps when users routinely need several traits in scope to call methods (`use my_crate::prelude::*;`). It hurts when it exports types or glob-imports names that collide with user code.

```rust
pub mod prelude {
    pub use crate::Validate;
    pub use crate::Render;
}
```

- Put traits in a prelude, not types, unless the types are ubiquitous in user signatures.
- Keep it small and documented.
- Never require the prelude for basic use; root re-exports must be sufficient.

### Step 8: Verify

```sh
cargo check --all-targets
cargo clippy --all-targets -- -W unreachable_pub
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps
cargo public-api            # optional tool; report Not run if missing
cargo semver-checks         # optional tool; report Not run if missing
```

Review rendered docs: the crate root page should list the intended API, and private modules should not appear.

## Common Anti-Patterns

| Anti-pattern | Why it hurts | Do instead |
|--------------|--------------|------------|
| `pub mod` for every internal module | Module tree becomes SemVer surface | Private `mod` + root `pub use` |
| `pub` on internal items inside private modules that are never re-exported | Ambiguous intent | `pub(crate)` or `pub(super)` (facade items that are re-exported must stay `pub`) |
| Returning `pub(crate)` or private types from `pub fn` | `private_interfaces` error or awkward API | Make type public or wrap it |
| Private dependency types in public signatures | Users inherit dependency versions and breaks | Return std types / `impl Trait`, or re-export intentionally |
| Using `#[doc(hidden)]` as if it were privacy | Hidden items stay public and callable | Restrict visibility; document hidden items as unstable |
| Glob re-exports `pub use module::*` at the root | Accidental exports when items are added | Name each re-export |
| Prelude full of types and macros | Name collisions via glob import | Prelude of traits only, optional |
| Removing old public paths in a minor release | Breaks downstream imports | Keep deprecated compatibility re-exports |

## Stop Rules

Stop and ask the user or maintainer when:

- Tightening visibility or moving modules would remove or rename a path that is already public in a released version.
- A dependency type in the public API cannot be hidden without changing documented behaviour.
- It is unclear whether a module or re-export is intended as public API (no docs, no changelog evidence).
- Making an item public would expose invariants that the type cannot enforce.
- `#[doc(hidden)]` items are known to be used downstream (for example macro support); changing them may break users even though they are undocumented.

## References

- [Visibility and facade patterns](references/visibility-and-facade-patterns.md)
- [Leak lints, doc attributes, and preludes](references/leak-lints-docs-and-preludes.md)
