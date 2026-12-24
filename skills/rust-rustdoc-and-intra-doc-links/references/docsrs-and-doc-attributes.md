# docs.rs Metadata and `doc` Attributes

## `[package.metadata.docs.rs]`

| Key | Purpose | Typical value |
| --- | --- | --- |
| `all-features` | Document optional features | `true` for libraries with features |
| `features` | Document a specific feature list | `["serde", "gzip"]` (alternative to `all-features`) |
| `no-default-features` | Disable defaults when combined with `features` | `true` |
| `rustdoc-args` | Extra rustdoc flags | `["--cfg", "docsrs"]` |
| `cargo-args` | Extra cargo flags | rarely needed |
| `default-target` | Target shown by default | `"x86_64-unknown-linux-gnu"` |
| `targets` | Additional targets to build | `["wasm32-unknown-unknown"]` |

Recommended baseline:

```toml
[package.metadata.docs.rs]
all-features = true
rustdoc-args = ["--cfg", "docsrs"]
```

## Feature labels

Feature-gated items should say which feature enables them. Use a nightly docs attribute behind `cfg(docsrs)` so stable users are unaffected:

```rust
#![cfg_attr(docsrs, feature(doc_cfg))]

#[cfg(feature = "serde")]
#[cfg_attr(docsrs, doc(cfg(feature = "serde")))]
pub mod serde_support {}
```

- `doc_cfg` is the current name on nightly; `doc_auto_cfg` was the earlier name and was merged/renamed. If a build fails with an unknown feature gate, check the nightly toolchain version and switch names.
- `doc(cfg(...))` can express compound conditions: `doc(cfg(any(feature = "a", feature = "b")))`.

## `doc` attribute reference

| Attribute | Effect | Use |
| --- | --- | --- |
| `#[doc = "..."]` | Same as `///` | Generated docs |
| `#[doc(hidden)]` | Hide from docs; item stays public | Macro support items, unstable internals |
| `#[doc(inline)]` | Inline a re-export into the current module's docs | Facade crates |
| `#[doc(no_inline)]` | Show re-export as a re-export | When the origin module matters |
| `#[doc(alias = "...")]` | Extra search terms | Renamed or commonly misremembered names |
| `#[doc(cfg(...))]` | Show a cfg badge | Feature or platform gating |
| `#[doc(include = "file.md")]` | Include external Markdown as docs | Share README as crate docs |

Include a README as crate docs:

```rust
#![doc = include_str!("README.md")] // path relative to this source file
```

Keep README examples as Rust code fences so they are compiled as doctests.

## Section templates

````rust
/// One-line summary ending with a period.
///
/// Longer explanation: behaviour, invariants, complexity, defaults.
///
/// # Examples
///
/// ```
/// let value = 1 + 1;
/// assert_eq!(value, 2);
/// ```
///
/// # Errors
///
/// Returns `Err(...)` when ...
///
/// # Panics
///
/// Panics if ...
///
/// # Safety
///
/// The caller must ensure ...
pub fn template() {}
````

Order sections consistently: summary, details, Examples, Errors, Panics, Safety, then any crate-specific sections.

## Checklist

- [ ] `[package.metadata.docs.rs]` present with `all-features = true` (if features exist).
- [ ] `rustdoc-args = ["--cfg", "docsrs"]` set if feature labels are used.
- [ ] Nightly doc attributes gated with `cfg_attr(docsrs, ...)`.
- [ ] Facade re-exports use `#[doc(inline)]` where flattening is intended.
- [ ] `#[doc(hidden)]` items are intentional and noted as non-stable.
- [ ] Local nightly docs build with `--cfg docsrs` succeeds without warnings.
