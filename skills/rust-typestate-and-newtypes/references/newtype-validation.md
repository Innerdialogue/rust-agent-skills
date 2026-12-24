# Newtypes and Validation

## Anatomy of a validated newtype

```rust
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct Username(String);

#[derive(Debug, PartialEq, Eq)]
pub enum UsernameError {
    Empty,
    TooLong,
    InvalidChar(char),
}

impl TryFrom<String> for Username {
    type Error = UsernameError;

    fn try_from(value: String) -> Result<Self, Self::Error> {
        if value.is_empty() {
            return Err(UsernameError::Empty);
        }
        if value.chars().count() > 32 {
            return Err(UsernameError::TooLong);
        }
        if let Some(c) = value.chars().find(|c| !(c.is_ascii_alphanumeric() || *c == '_')) {
            return Err(UsernameError::InvalidChar(c));
        }
        Ok(Username(value))
    }
}

impl Username {
    pub fn as_str(&self) -> &str { &self.0 }
}
```

Properties:

- The field is private, so the only way to get a `Username` is through validation.
- Accessors return borrows (`&str`) so callers do not need to unwrap or clone.
- Implement `AsRef<str>`, `Display`, or `Borrow<str>` when it helps interoperability.

## Derives and impls to review

| Impl | Risk |
|---|---|
| `Default` | May create an invalid value |
| `From<String>` | Infallible conversion bypasses validation; prefer `TryFrom` |
| `DerefMut` to the inner type | Lets callers mutate into an invalid state |
| `Deserialize` (external crate) | Must validate during deserialization, e.g. with a validating attribute or a custom implementation |
| `Deref` to the inner type | Usually fine for read access, but exposes the inner API |

## Units

```rust
#[derive(Debug, Clone, Copy, PartialEq, PartialOrd)]
pub struct Millis(pub u64);

#[derive(Debug, Clone, Copy, PartialEq, PartialOrd)]
pub struct Seconds(pub u64);

impl From<Seconds> for Millis {
    fn from(s: Seconds) -> Self { Millis(s.0 * 1_000) }
}
```

Explicit conversions document unit changes. Do not implement both directions implicitly if rounding could lose information.

## NonZero types

`std::num` provides `NonZeroU8` ... `NonZeroUsize` and signed variants.

```rust
use std::num::NonZeroUsize;

pub struct Chunks { size: NonZeroUsize }

impl Chunks {
    pub fn new(size: usize) -> Option<Self> {
        NonZeroUsize::new(size).map(|size| Chunks { size })
    }

    pub fn count_for(&self, len: usize) -> usize {
        len.div_ceil(self.size.get())
    }
}
```

Because `NonZeroUsize` has a niche, `Option<NonZeroUsize>` has the same size as `usize`.

## IDs

```rust
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct UserId(u64);

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct OrderId(u64);

// fn load_order(id: UserId) cannot be called with an OrderId by mistake.
```

Distinct ID newtypes prevent mixing identifiers that share the same underlying integer type.
