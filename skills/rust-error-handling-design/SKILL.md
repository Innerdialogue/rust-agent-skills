---
name: rust-error-handling-design
description: Design Rust error handling - choose thiserror-style structured error enums for libraries versus anyhow-style boxed errors for applications, model errors callers must match on, attach sources with #[source] or #[from], convert with the ? operator and From, add context as errors propagate, and remove unwrap/expect from library paths. Use when creating or revising error types, when errors lose their cause or context, when library functions panic on recoverable failures, or when deciding how a crate should expose failures to callers.
---

# Rust Error Handling Design

## Overview

Errors are part of a crate's API. Libraries should return structured errors that callers can inspect and match on. Applications usually care about reporting a failure with context, so a flexible boxed error is often enough. In both cases the cause chain must be preserved and recoverable failures must not panic.

**Core principle:** return errors that tell the caller what went wrong and why, and let the caller decide how to handle them.

## When to Use

- Designing error types for a new crate, module, or public function.
- Library code panics with `unwrap`, `expect`, or `panic!` on input or I/O failures.
- Errors are strings everywhere, so callers cannot distinguish cases.
- Causes are lost when errors are converted or logged.
- Choosing between structured enums and boxed dynamic errors.

**When NOT to use:** diagnosing one specific runtime failure (use `rust-systematic-debugging`), or migrating an existing public error type (combine with `rust-deprecation-migration`).

## Library vs Application

| Question | Library | Application / binary |
|---|---|---|
| Must callers match on error kinds? | Often yes | Rarely |
| Preferred shape | Structured enum (manual or `thiserror`) | Boxed error (`Box<dyn Error + Send + Sync>` or `anyhow`) |
| Stability | Public error types are part of semver | Internal |
| Messages | Precise, stable wording | Human-readable context for operators |

`thiserror` and `anyhow` are third-party crates. Use them only if the project already depends on them or the user approves adding a dependency. The same design works with manual `impl` blocks.

## Rules

1. **Use `Result<T, E>` for recoverable failures.** Reserve panics for violated invariants and programmer bugs.
2. **Design one error enum per module or subsystem**, with variants that name failure cases callers may handle differently.
3. **Carry useful data** in variants: the offending input, the path, the expected and actual values.
4. **Preserve causes.** Store the underlying error and expose it through `Error::source`.
5. **Implement `std::error::Error` and `Display`** for public error types; derive or implement `Debug`.
6. **Implement `From`** for lower-level errors so `?` converts automatically, but only when the conversion is unambiguous.
7. **Do not use `unwrap`/`expect` in library paths** on recoverable conditions. `expect` is acceptable for invariants, with a message explaining the invariant.
8. **Add context at the layer that knows it** (file name, operation, item), not at every layer.
9. **Mark public error enums `#[non_exhaustive]`** if new variants are likely, so adding one is not a breaking change.
10. **Keep `Send + Sync + 'static`** on error types that cross threads or are boxed, unless there is a reason not to.

## Structured error enum (manual, no dependencies)

```rust
use std::fmt;
use std::num::ParseIntError;

#[derive(Debug)]
#[non_exhaustive]
pub enum ConfigError {
    Read { path: String, source: std::io::Error },
    Parse { line: usize, source: ParseIntError },
    MissingKey(&'static str),
}

impl fmt::Display for ConfigError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ConfigError::Read { path, .. } => write!(f, "failed to read config {path}"),
            ConfigError::Parse { line, .. } => write!(f, "invalid number on line {line}"),
            ConfigError::MissingKey(key) => write!(f, "missing key {key}"),
        }
    }
}

impl std::error::Error for ConfigError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            ConfigError::Read { source, .. } => Some(source),
            ConfigError::Parse { source, .. } => Some(source),
            ConfigError::MissingKey(_) => None,
        }
    }
}
```

Keep the top-level `Display` message about this layer's failure and leave the cause to `source()`; callers that print the chain will show both.

## The same type with thiserror (if already a dependency)

```rust
#[derive(Debug, thiserror::Error)]
#[non_exhaustive]
pub enum ConfigError {
    #[error("failed to read config {path}")]
    Read { path: String, #[source] source: std::io::Error },
    #[error("invalid number on line {line}")]
    Parse { line: usize, #[source] source: std::num::ParseIntError },
    #[error("missing key {0}")]
    MissingKey(&'static str),
}
```

`#[from]` both stores the cause and generates `From`. Use it only when every error of that source type maps to exactly one variant.

## The ? operator and From

```rust
#[derive(Debug)]
enum LoadError {
    Io(std::io::Error),
}

impl From<std::io::Error> for LoadError {
    fn from(e: std::io::Error) -> Self { LoadError::Io(e) }
}

fn load(path: &str) -> Result<String, LoadError> {
    let text = std::fs::read_to_string(path)?; // converts io::Error via From
    Ok(text)
}
```

If the conversion loses context (which file?), use `map_err` to build a richer variant instead of a blanket `From`.

```rust
#[derive(Debug)]
enum ConfigError {
    Read { path: String, source: std::io::Error },
}

fn load_with_path(path: &str) -> Result<String, ConfigError> {
    std::fs::read_to_string(path).map_err(|source| ConfigError::Read { path: path.to_owned(), source })
}
```

## Application-level boxed errors

```rust
type AppResult<T> = Result<T, Box<dyn std::error::Error + Send + Sync>>;

fn run() -> AppResult<()> {
    let _text = std::fs::read_to_string("config.txt")?;
    let _port: u16 = "8080".parse()?;
    Ok(())
}
```

Any error implementing `Error + Send + Sync + 'static` converts into this boxed type with `?`. For richer context, wrap errors in a small context type or use `anyhow::Context` if `anyhow` is already a dependency.

## Removing unwrap in library paths

```rust
// Before: panics on malformed input.
pub fn parse_port_bad(s: &str) -> u16 {
    s.parse().unwrap()
}

// After: the caller decides.
pub fn parse_port(s: &str) -> Result<u16, std::num::ParseIntError> {
    s.parse()
}
```

Acceptable panics: impossible states proven by construction, and tests. Document panics that remain in public functions in a "# Panics" rustdoc section.

Details: [references/error-type-patterns.md](references/error-type-patterns.md) and [references/propagation-and-context.md](references/propagation-and-context.md).

## Anti-patterns

- `Result<T, String>` in library APIs: callers cannot match, and causes are lost.
- One giant crate-wide error enum that every module depends on.
- Converting every error to a string with `format!("{e}")` and dropping the source.
- `unwrap()` on locks, files, parsing, or environment variables in library code.
- Catching all errors and returning a default value silently.
- Adding a dependency just for error derives without approval.
- Exposing third-party error types in public variants without considering semver coupling.

## Stop Rules

- Stop and ask before changing a public error type's variants, fields, or trait impls in a library.
- Stop and ask before adding `thiserror` or `anyhow` to a project that does not use them.
- If callers rely on matching current variants, plan a deprecation path rather than changing them in place.

## Verification Checklist

- [ ] Recoverable failures return `Result`; remaining panics are invariants and documented
- [ ] Public errors implement `Debug`, `Display`, and `std::error::Error`
- [ ] Causes preserved through `source()`
- [ ] Context added where the information exists
- [ ] Library vs application error style chosen deliberately
- [ ] Public error enums considered for `#[non_exhaustive]`
- [ ] `cargo check --all-targets` and `cargo test` pass
- [ ] `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps` passes

## References

- [references/error-type-patterns.md](references/error-type-patterns.md): enum design, manual and derive-based implementations, non_exhaustive, and boxing.
- [references/propagation-and-context.md](references/propagation-and-context.md): the ? operator, From conversions, map_err, context, and reporting chains.
