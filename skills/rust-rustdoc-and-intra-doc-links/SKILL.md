---
name: rust-rustdoc-and-intra-doc-links
description: "Write and enforce high-signal rustdoc for Rust crates: crate-level //! overviews with quick starts, /// item docs with Examples/Errors/Panics/Safety sections, runnable doctests, intra-doc links and disambiguators, RUSTDOCFLAGS=-D warnings, missing_docs, broken_intra_doc_links, docs.rs metadata, and doc(inline)/doc(hidden). Use when documenting a public API, fixing broken doc links, or setting up docs.rs builds."
---

# Rust rustdoc and Intra-Doc Links

## Overview

Rustdoc is the public contract of a library. A good doc page answers four questions without opening the source: what the item does, how to call it, what can go wrong, and where to go next. Intra-doc links turn the API into a navigable graph, and CI lints keep that graph from rotting. This skill covers doc structure, link correctness, and the tooling gates that enforce both.

Doctest mechanics (hidden lines, `no_run`, `compile_fail`) are summarised here; for deeper doctest work see `rust-doctest-and-examples`.

## When to Use (and When Not To)

Use when:

- Adding or reviewing docs for a public crate, module, type, trait, function, or feature-gated item.
- `cargo doc` warns about broken or ambiguous intra-doc links, private links, or missing docs.
- Setting up docs.rs metadata (`[package.metadata.docs.rs]`, feature labels).
- Re-exports show up duplicated, missing, or leaking private module paths in generated docs.

Do not use when:

- The task is only about making doctests run or adding `examples/` (see `rust-doctest-and-examples`).
- The task is packaging/publishing hygiene beyond docs (see `rust-crate-publishing-checklist`).
- The docs are for an internal binary with no library API; short `//` comments suffice.

## Core Rules

1. **Every library crate gets a `//!` overview at the top of `src/lib.rs`.** One-paragraph purpose, a runnable quick-start, and pointers to key modules or types.
2. **Document the contract, not the signature.** Say what the function guarantees, not "returns a `Vec<u8>`".
3. **Use standard sections where they apply:** `# Examples`, `# Errors`, `# Panics`, `# Safety` (mandatory for `unsafe fn`, unsafe traits, and functions with unsafe preconditions).
4. **Examples must compile.** Prefer runnable doctests with assertions; hide setup with `# `.
5. **Link instead of repeating.** Reference related items with intra-doc links such as [`ConfigBuilder`]; never write bare URLs to your own docs.
6. **Disambiguate when a name resolves to more than one item** using `fn@`, `struct@`, `trait@`, `mod@`, `macro@`, `type@`, `const@`, or parenthesised forms like `foo()`.
7. **Deny doc warnings in CI:** `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps`. Enable `missing_docs` for public libraries.
8. **Hide what is public only for technical reasons** with `#[doc(hidden)]`; flatten re-exported facades with `#[doc(inline)]`.
9. **Configure docs.rs explicitly** so all features are documented and feature-gated items are labelled.

## Workflow

### Step 1: Crate-level overview

Before:

```rust
// src/lib.rs
pub mod config {
    pub struct Config;
}
```

After:

````rust
//! # acme-config
//!
//! Loads and validates Acme configuration files.
//!
//! ## Quick start
//!
//! ```
//! # use std::error::Error;
//! # fn main() -> Result<(), Box<dyn Error>> {
//! let cfg = acme_config::Config::from_str("port = 8080")?;
//! assert_eq!(cfg.port(), 8080);
//! # Ok(())
//! # }
//! ```
//!
//! See [`Config`] for the validated configuration type and
//! [`ConfigBuilder`] for programmatic construction.

#![warn(missing_docs)]

pub use config::{Config, ConfigBuilder};
/// Configuration types.
pub mod config {
    /// Validated configuration.
    pub struct Config {
        port: u16,
    }
    impl Config {
        /// Parses configuration text.
        pub fn from_str(_: &str) -> Result<Self, std::convert::Infallible> {
            Ok(Self { port: 8080 })
        }
        /// Returns the configured port.
        pub fn port(&self) -> u16 {
            self.port
        }
    }
    /// Builds a [`Config`] programmatically.
    pub struct ConfigBuilder;
}
````

Keep the quick start short (under ~15 lines) and runnable.

### Step 2: Item docs with standard sections

````rust
/// Parses a `key = value` configuration from `input`.
///
/// Blank lines and lines starting with `#` are ignored.
///
/// # Examples
///
/// ```
/// # use std::error::Error;
/// # fn main() -> Result<(), Box<dyn Error>> {
/// let cfg = acme_config::parse("port = 9000")?;
/// assert_eq!(cfg.get("port"), Some("9000"));
/// # Ok(())
/// # }
/// ```
///
/// # Errors
///
/// Returns [`ParseError`] when a non-blank line has no `=`, or when a
/// key appears twice.
///
/// # Panics
///
/// Panics if `input` is longer than `u32::MAX` bytes. This cannot happen
/// on supported targets in practice; use [`try_parse_bytes`] for
/// untrusted input of arbitrary size.
pub fn parse(input: &str) -> Result<Map, ParseError> {
    let _ = input;
    Ok(Map)
}
pub struct Map;
impl Map { pub fn get(&self, _: &str) -> Option<&str> { Some("9000") } }
#[derive(Debug)] pub struct ParseError;
impl std::fmt::Display for ParseError { fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result { f.write_str("parse error") } }
impl std::error::Error for ParseError {}
pub fn try_parse_bytes(_: &[u8]) -> Result<Map, ParseError> { Ok(Map) }
````

Section guidance:

| Section | Required when | Content |
| --- | --- | --- |
| `# Examples` | Almost every public item | Minimal, runnable, asserts behaviour |
| `# Errors` | Returns `Result` | Which error variants/conditions, and why |
| `# Panics` | Can panic on some inputs | Exact precondition that triggers the panic |
| `# Safety` | `unsafe fn`, `unsafe trait`, unsafe preconditions on safe fns | Caller obligations, invariants, aliasing/lifetime rules |
| `# Abort` / `# Undefined Behavior` | Rare; FFI or aborting code | When the process aborts or UB can occur |

Unsafe example:

```rust
/// Reads `len` bytes starting at `ptr`.
///
/// # Safety
///
/// - `ptr` must be valid for reads of `len` bytes and properly aligned.
/// - The memory must not be mutated for the duration of the returned slice's lifetime.
/// - `len` must not exceed `isize::MAX`.
pub unsafe fn read_bytes<'a>(ptr: *const u8, len: usize) -> &'a [u8] {
    // SAFETY: caller guarantees validity, alignment, and immutability (see # Safety).
    unsafe { std::slice::from_raw_parts(ptr, len) }
}
```

### Step 3: Doctest discipline (summary)

- `# ` (hash + space) hides a line from rendered docs but still compiles it.
- Default fences run: compiled and executed. Use assertions.
- `no_run`: compiled, not executed (network, filesystem side effects, infinite loops).
- `compile_fail`: must fail to compile; add an error code (`compile_fail,E0277`) so it fails for the intended reason.
- `should_panic`: must panic at runtime.
- `ignore`: neither compiled nor run. Avoid; use `text` fences for non-Rust content and `ignore` only for platform-specific code that cannot compile elsewhere.
- `? ` works in doctests only inside an implicit or hidden `fn main` returning `Result`; wrap with hidden lines.

### Step 4: Intra-doc links

Syntax:

```rust
/// See [`Config`] for details.                 // shortcut reference link
/// Built by [`ConfigBuilder::new`].            // associated item
/// Compare [`crate::parse`].                   // absolute crate path
/// Alias text: [the builder][`ConfigBuilder`]. // custom label
/// Explicit target: [the configuration](crate::Config). // label differs from target
pub struct Parser;
/// Validated configuration.
pub struct Config;
/// Builds a [`Config`].
pub struct ConfigBuilder;
impl ConfigBuilder {
    /// Creates an empty builder.
    pub fn new() {}
}
/// Parses configuration text.
pub fn parse() {}
```

Rules:

- Prefer shortcut links [`Item`]; they resolve relative to the current module, then by re-export.
- Use full paths (`crate::module::Item`) when the short name is ambiguous or not in scope.
- Link to primitives and std items works too: [`str`], [`Vec`], [`std::io::Error`].
- Link only to items visible from the documented crate. Linking to private items from public docs produces `rustdoc::private_intra_doc_links` warnings.
- Escape literal backticks you do not want linked, or use plain code spans for non-items.

Disambiguators (when the same name exists in several namespaces):

| Goal | Write |
| --- | --- |
| Function | [`fn@foo`] or [`foo()`] |
| Macro | [`macro@foo`] or [`foo!`] |
| Struct / enum / union | [`struct@Foo`] / [`enum@Foo`] |
| Trait | [`trait@Foo`] |
| Module | [`mod@foo`] |
| Type alias | [`type@Foo`] |
| Constant / static | [`const@FOO`] / [`static@FOO`] |
| Derive macro | [`derive@Foo`] |

Example ambiguity: a module `fmt` and a function `fmt`:

```rust
/// Formats using [`mod@fmt`] helpers; see also [`fn@fmt`].
pub struct Doc;
pub mod fmt {}
pub fn fmt() {}
```

### Step 5: Enforce quality in CI

```bash
# Fail on any rustdoc warning (broken/ambiguous/private links, bad code blocks)
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps --all-features

# Check docs build with default features only too (feature-gated links can break)
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps --no-default-features

# Run doctests
cargo test --doc
```

Crate-level lints (in `src/lib.rs`):

```rust
//! Lint configuration for this crate.
#![warn(missing_docs)]
#![deny(rustdoc::broken_intra_doc_links)]
#![warn(rustdoc::private_intra_doc_links)]
```

Notes:

- `rustdoc::broken_intra_doc_links` is warn-by-default; `deny` makes local `cargo doc` fail too.
- `missing_docs` on a large legacy crate: enable as `warn`, fix module by module, then raise to `deny`.
- `--no-deps` keeps dependency docs out of the build and the log.

### Step 6: docs.rs metadata

```toml
[package.metadata.docs.rs]
all-features = true
rustdoc-args = ["--cfg", "docsrs"]
```

Label feature-gated items. On current nightly docs.rs builds, `doc_cfg` is the supported name; older toolchains used `doc_auto_cfg`. Gate it behind the `docsrs` cfg so stable builds are unaffected:

```rust
#![cfg_attr(docsrs, feature(doc_cfg))]

/// Compression support (requires the `gzip` feature).
#[cfg(feature = "gzip")]
#[cfg_attr(docsrs, doc(cfg(feature = "gzip")))]
pub fn compress(input: &[u8]) -> Vec<u8> {
    input.to_vec()
}
```

To document locally with the same cfg on nightly:

```bash
RUSTDOCFLAGS="--cfg docsrs -D warnings" cargo +nightly doc --no-deps --all-features
```

### Step 7: `doc(inline)` and `doc(hidden)`

- `#[doc(inline)]` on a `pub use` renders the re-exported item as if defined here (flattens facades). Public re-exports from other modules are inlined by default only in some cases; be explicit for facade crates.
- `#[doc(no_inline)]` forces the re-export to appear as a re-export line instead.
- `#[doc(hidden)]` removes an item from docs while keeping it public. Use for items that macros or generated code must reach, or unstable internals. Hidden public items are still public API for SemVer.

```rust
#[doc(inline)]
pub use crate::config::Config;

/// Internal: used by `acme_config::declare!`. Not part of the stable API.
#[doc(hidden)]
pub mod __private {
    pub fn helper() {}
}

pub mod config {
    /// Validated configuration.
    pub struct Config;
}
```

## Common Anti-Patterns

| Anti-pattern | Why it hurts | Fix |
| --- | --- | --- |
| Docs restating the signature ("Gets the port.") | Adds no information | Document guarantees, units, defaults, edge cases |
| `unsafe fn` without `# Safety` | Callers cannot know obligations | Always write `# Safety` with a bullet per obligation |
| `Result`-returning fn without `# Errors` | Users cannot handle failures correctly | List conditions and error variants |
| URLs to docs.rs for own items | Break when versions change; not checked | Intra-doc links |
| Ignoring broken-link warnings locally | Broken navigation on docs.rs | `-D warnings` in CI |
| `ignore` on doctests that fail | Silent doc rot | Fix, or `no_run` / `text` |
| Documenting feature-gated items without labels | Users cannot tell why an item is missing | `doc(cfg(...))` + docs.rs `docsrs` cfg |
| `#[doc(hidden)]` to "unpublish" API | Still public; still SemVer-relevant | Keep private or accept API status |
| Crate with no `//!` docs | Landing page is a bare item list | Add overview and quick start |

## Stop Rules

- Stop and run `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps --all-features` before declaring doc work done; unresolved warnings mean not done.
- Stop and ask before enabling `#![deny(missing_docs)]` on a large crate that currently lacks docs; propose a staged `warn` rollout.
- Stop and check the toolchain if `doc_auto_cfg`/`doc_cfg` fails on stable; these are nightly-only and must be behind `cfg_attr(docsrs, ...)`.
- Stop and move to `rust-doctest-and-examples` if the problem is purely doctest execution or `examples/` builds.
- Never edit files outside the crate's docs, manifest docs metadata, and CI doc job as part of this skill.

## References

- [references/intra-doc-links-and-lints.md](references/intra-doc-links-and-lints.md) — link syntax, resolution, disambiguators, and rustdoc lint table with fixes.
- [references/docsrs-and-doc-attributes.md](references/docsrs-and-doc-attributes.md) — docs.rs metadata, feature labels, `doc` attributes, and section templates.
