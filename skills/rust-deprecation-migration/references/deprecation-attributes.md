# Deprecation Attributes in Rust

How to write `#[deprecated]` so users get a clear, actionable migration pointer, item by item.

## Syntax

```rust
#[deprecated]
#[deprecated(since = "1.4.0")]
#[deprecated(note = "use `Duration::from_millis` instead")]
#[deprecated(since = "1.4.0", note = "use `Duration::from_millis` instead")]
```

The `deprecated` lint is **warn by default**. When a use is reported, rustc prints the item kind and path, then the `note` text after a colon:

```text
error: use of deprecated function `depmig_b_retry::retry_allowed`: use `RetryPolicy::should_retry` instead
```

(That is an error only because the caller opted into `#![deny(deprecated)]`; downstream crates see a warning unless they deny it.)

## Rules for a good deprecation

1. **Always set `since`** to the crate version that introduces the deprecation. It tells users how long the shim has existed and helps plan removal.
2. **Always set `note`**, and name the replacement precisely: `use `NewType::method` instead`. If there is no direct replacement, say what to do instead (`note = "handle timeouts with `Deadline` instead"`).
3. **Add `#[doc(alias = "old_name")]` on the replacement** so rustdoc search for the old name finds the new item. An alias on the old item with the new name also helps.
4. **Document the deprecation in the item's doc comment** with a link: `Deprecated: use [`Duration::from_millis`]`.
5. **Mention it in release notes / CHANGELOG** for the `since` version, with a before/after snippet.

## Item by item

### Functions and methods

```rust
#[deprecated(since = "2.1.0", note = "use `RetryPolicy::should_retry` instead")]
#[doc(alias = "should_retry")]
pub fn retry_allowed(attempt: u32, max_attempts: u32) -> bool {
    RetryPolicy::new(max_attempts).should_retry(attempt)
}
```

Keep the signature unchanged. Methods on a non-deprecated type can be deprecated individually.

### Structs, enums, and unions

Deprecating the type warns on uses of the type name (annotations, paths, constructors). Prefer this over deprecating a re-export (see below).

```rust
#[deprecated(since = "1.4.0", note = "use `Duration` instead")]
pub struct TimeoutMs(pub u64);
```

If the old type still exists as its own type, add `From`/`TryFrom` conversions to and from the replacement.

### Type aliases for renames

When the new type is the same type under a new name, an alias keeps every existing annotation and associated-function call working:

```rust
#[deprecated(since = "1.4.0", note = "use `Duration` instead")]
#[doc(alias = "Duration")]
pub type Timeout = Duration;
```

### Enum variants and struct fields

```rust
pub enum Mode {
    Fast,
    #[deprecated(since = "3.2.0", note = "use `Mode::Fast` instead")]
    Quick,
}

pub struct Config {
    pub retries: u32,
    #[deprecated(since = "3.2.0", note = "use `retries` instead")]
    pub retry_count: u32,
}
```

Removing a public variant or field is breaking. If the struct is not `#[non_exhaustive]` and has public fields, downstream struct literals that name the old field keep compiling (with a warning) while the field exists; removing it breaks them. Exhaustive enums with a deprecated variant still require downstream matches to handle it until it is removed.

### Traits and trait items

Deprecating a trait warns where the trait is used (bounds, impls, imports). If a trait is superseded, consider a blanket bridge so old implementations keep working:

```rust
#[deprecated(since = "4.0.0", note = "implement `Encode` instead")]
pub trait OldEncode { fn encode_old(&self) -> Vec<u8>; }
```

Do not add required methods to a public trait as part of a migration; that breaks existing implementations. Provide a default method or a new trait.

### Modules and re-exports

```rust
#[deprecated(since = "1.2.0", note = "use `codec::frame` instead")]
pub mod framing {
    pub use crate::codec::frame::*;
}
```

**Pitfall with `pub use`:** on rustc 1.85.1, putting `#[deprecated]` on a `pub use` re-export (`#[deprecated(...)] pub use self::Duration as TimeoutMs;`) did **not** produce a `deprecated` warning when downstream code named the alias in type position, even with `#![deny(deprecated)]`. Verify any re-export deprecation with a small `#![deny(deprecated)]` probe. When the warning matters, deprecate the original item, or use a deprecated `pub type` alias instead.

### Macros

`#[deprecated]` on a `macro_rules!` definition is not a reliable migration signal. Document the replacement in the macro's docs and release notes, and provide the new macro alongside.

## Checking deprecations

```sh
cargo build                                   # shows deprecated warnings
RUSTFLAGS="-D deprecated" cargo check --all-targets   # turns leftovers into errors
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps         # broken links after renames
```

Deprecations used inside the defining crate also warn, unless the use is inside an item that is itself `#[deprecated]` or the code allows the lint. That is useful: internal calls to deprecated items show up in your own build.
