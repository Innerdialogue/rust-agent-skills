# Error Type Patterns

## Choosing the shape

| Shape | Good for | Weakness |
|---|---|---|
| Structured enum | Libraries; callers branch on variants | More code; part of public API |
| Struct with kind field | Many similar cases sharing data | Less precise matching |
| `Box<dyn Error + Send + Sync>` | Applications; quick propagation | Callers cannot easily match |
| Opaque struct wrapping an enum | Libraries that want to hide details | Extra accessors needed |

## Manual implementation template

```rust
use std::fmt;

#[derive(Debug)]
pub enum DbError {
    Connection(std::io::Error),
    NotFound { table: &'static str, id: u64 },
    Corrupt { detail: String },
}

impl fmt::Display for DbError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            DbError::Connection(_) => f.write_str("database connection failed"),
            DbError::NotFound { table, id } => write!(f, "{table} row {id} not found"),
            DbError::Corrupt { detail } => write!(f, "corrupt data: {detail}"),
        }
    }
}

impl std::error::Error for DbError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            DbError::Connection(e) => Some(e),
            _ => None,
        }
    }
}
```

## thiserror equivalents (only if already a dependency)

| Manual code | thiserror attribute |
|---|---|
| `Display` match | `#[error("...")]` on each variant |
| `source()` returning a field | `#[source]` on the field, or a field named `source` |
| `From` impl plus source | `#[from]` |
| Transparent wrapper | `#[error(transparent)]` |

## Non-exhaustive error enums

```rust
#[derive(Debug)]
#[non_exhaustive]
pub enum ApiError {
    Timeout,
    Unauthorized,
}
```

Downstream crates must include a wildcard arm when matching `ApiError`, so adding a variant later does not break them. Inside the defining crate, matches remain exhaustive.

## Opaque error type

```rust
#[derive(Debug)]
pub struct ParseError {
    kind: ParseErrorKind,
}

#[derive(Debug)]
enum ParseErrorKind {
    UnexpectedEnd,
    BadToken(String),
}

impl ParseError {
    pub fn is_unexpected_end(&self) -> bool {
        matches!(self.kind, ParseErrorKind::UnexpectedEnd)
    }
}
```

Callers get predicate methods instead of direct access to variants, so internal representation can change. Remember to implement `Display` and `Error` too.

## Boxing in applications

```rust
type DynError = Box<dyn std::error::Error + Send + Sync + 'static>;

fn main_like() -> Result<(), DynError> {
    let n: i32 = "42".parse()?;
    if n < 0 {
        return Err("negative value".into()); // &str and String convert into boxed errors
    }
    Ok(())
}
```

## Auto traits

Check that public error types remain `Send + Sync` if they used to be. Storing `Rc<...>` in an error makes it non-`Send`. This matters when errors are boxed as `dyn Error + Send + Sync` or sent across threads.
