# Visibility and Facade Patterns

## 1. Visibility decision table

| Who needs the item? | Modifier |
|---------------------|----------|
| Only the defining module (and its children) | none |
| Sibling items in the parent module | `pub(super)` |
| Several modules inside one subsystem | `pub(in crate::subsystem)` |
| Anywhere in the crate, not outside | `pub(crate)` |
| Downstream crates | `pub` + facade re-export |
| Macros exported to downstream crates | `#[doc(hidden)] pub` in a hidden module |

Rules of thumb:

- Fields follow the same rules. A `pub` struct with private fields keeps invariants enforceable; public fields are API.
- Enum variants inherit the enum's visibility; they cannot be restricted individually.
- Trait items inherit the trait's visibility.
- `pub use` can re-export an item at a wider visibility than the module it lives in, which is how private modules feed a public facade.

## 2. Facade layout

```text
src/
  lib.rs          # crate docs, lint config, private mod list, pub use facade
  config.rs       # pub(crate) items
  error.rs
  parse/
    mod.rs
    lexer.rs      # pub(super) helpers
```

```rust
// src/lib.rs
#![warn(unreachable_pub)]
#![warn(missing_docs)]

mod config;
mod error;
mod parse;

pub use config::{Config, ConfigBuilder};
pub use error::{ConfigError, Result};
pub use parse::parse;
```

Review checklist:

- [ ] Every `mod` in `lib.rs` is private unless the module itself is documented API.
- [ ] Every item users should name is reachable from the crate root or a documented public module.
- [ ] No `pub use ...::*` globs at the facade unless the set is intentionally open and reviewed.
- [ ] Re-exports are alphabetised or grouped by topic for reviewability.
- [ ] Each re-exported item has docs (on the item itself; re-exports show the original docs).

## 3. Public modules as deliberate namespaces

Public modules are fine when they express meaningful grouping:

```rust
pub mod prelude { /* traits */ }

pub mod sys {
    //! Platform-specific APIs.
    pub use crate::platform::Fd;
}
```

They are not fine when they merely mirror file layout (`pub mod util`, `pub mod helpers`, `pub mod internal`).

## 4. Refactoring layout without breaking users

1. Record current public paths (`cargo public-api`, or review docs output).
2. Introduce the new facade re-exports first; keep old paths.
3. Deprecate old paths with `#[deprecated]` and a note pointing to the new path.
4. Remove old paths only in a breaking release.

Compatibility shim example:

```rust
// old path: acme_core::config::parser::Config
#[doc(hidden)]
pub mod config {
    pub mod parser {
        #[deprecated(since = "0.5.0", note = "use `acme_core::Config`")]
        pub type Config = crate::Config;
    }
}
```

Note: a deprecated re-export still warns downstream users, which is intended but noisy; mention it in the changelog.

## 5. Integration tests and examples

Integration tests (`tests/`), examples, and doctests are external crates. They can only use the public API, which makes them a good check that the facade is sufficient:

```rust
// tests/facade.rs
use acme_core::{parse, Config};

#[test]
fn parses_via_facade() {
    let cfg: Config = parse("a=1").unwrap();
    assert_eq!(cfg.len(), 1);
}
```

If a test needs a crate-internal item, that is a signal to test it in a unit test inside the module, not to widen visibility.
