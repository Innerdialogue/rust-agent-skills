# Boundary Validation Patterns

Concrete, copy-ready Rust patterns for `axum` extractors, bounded collection deserialization, and structured `400`/`422` Problem Details responses.

## 1. Custom `ValidatedJson<T>` Extractor for `axum`

Separates transport/syntax failures (`400 Bad Request`, `413 Payload Too Large`, `415 Unsupported Media Type`) from domain parsing failures (`422 Unprocessable Entity`) and prevents raw `serde_json` internals from leaking to callers.

```rust
use axum::{
    Json,
    extract::{FromRequest, Request, rejection::JsonRejection},
    http::StatusCode,
    response::{IntoResponse, Response},
};
use serde::{Serialize, de::DeserializeOwned};

#[derive(Debug, Serialize)]
pub struct FieldError {
    pub field: &'static str,
    pub message: &'static str,
}

impl FieldError {
    pub const fn new(field: &'static str, message: &'static str) -> Self {
        Self { field, message }
    }
}

/// RFC 9457-style Problem Details payload.
#[derive(Debug, Serialize)]
pub struct ProblemDetails {
    pub title: &'static str,
    pub status: u16,
    pub detail: &'static str,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub errors: Vec<FieldError>,
}

pub enum ApiValidationError {
    MalformedJson,
    PayloadTooLarge,
    UnsupportedMediaType,
    Unprocessable(Vec<FieldError>),
}

impl IntoResponse for ApiValidationError {
    fn into_response(self) -> Response {
        let (status, body) = match self {
            Self::MalformedJson => (
                StatusCode::BAD_REQUEST,
                ProblemDetails {
                    title: "Bad Request",
                    status: 400,
                    detail: "Request body is not valid JSON or does not match the expected schema.",
                    errors: Vec::new(),
                },
            ),
            Self::PayloadTooLarge => (
                StatusCode::PAYLOAD_TOO_LARGE,
                ProblemDetails {
                    title: "Payload Too Large",
                    status: 413,
                    detail: "Request body exceeds the maximum allowed size.",
                    errors: Vec::new(),
                },
            ),
            Self::UnsupportedMediaType => (
                StatusCode::UNSUPPORTED_MEDIA_TYPE,
                ProblemDetails {
                    title: "Unsupported Media Type",
                    status: 415,
                    detail: "Expected Content-Type: application/json.",
                    errors: Vec::new(),
                },
            ),
            Self::Unprocessable(errors) => (
                StatusCode::UNPROCESSABLE_ENTITY,
                ProblemDetails {
                    title: "Validation Failed",
                    status: 422,
                    detail: "One or more fields failed validation.",
                    errors,
                },
            ),
        };
        (status, Json(body)).into_response()
    }
}

/// Deserializes `Dto` then parses it into domain type `T`.
pub struct ValidatedJson<Dto, T>(pub T, std::marker::PhantomData<Dto>);

impl<S, Dto, T> FromRequest<S> for ValidatedJson<Dto, T>
where
    S: Send + Sync,
    Dto: DeserializeOwned,
    T: TryFrom<Dto, Error = Vec<FieldError>>,
{
    type Rejection = ApiValidationError;

    async fn from_request(req: Request, state: &S) -> Result<Self, Self::Rejection> {
        let Json(dto) = Json::<Dto>::from_request(req, state).await.map_err(|rej| {
            tracing::debug!(error = %rej, "json extraction rejected");
            match rej {
                JsonRejection::BytesRejection(_) => ApiValidationError::PayloadTooLarge,
                JsonRejection::MissingJsonContentType(_) => ApiValidationError::UnsupportedMediaType,
                _ => ApiValidationError::MalformedJson,
            }
        })?;

        let domain = T::try_from(dto).map_err(ApiValidationError::Unprocessable)?;
        Ok(Self(domain, std::marker::PhantomData))
    }
}
```

## 2. Bounded `Vec` Deserialization (Cap Before Allocation)

Checking `vec.len() <= MAX` after `serde::Deserialize` still lets an attacker allocate a huge `Vec`. Enforce the cap inside the `SeqAccess` visitor:

```rust
use serde::{Deserialize, Deserializer, de::{self, SeqAccess, Visitor}};
use std::marker::PhantomData;

#[derive(Debug, Clone)]
pub struct BoundedVec<T, const MAX: usize>(Vec<T>);

impl<T, const MAX: usize> BoundedVec<T, MAX> {
    pub fn as_slice(&self) -> &[T] { &self.0 }
    pub fn into_vec(self) -> Vec<T> { self.0 }
}

impl<'de, T, const MAX: usize> Deserialize<'de> for BoundedVec<T, MAX>
where
    T: Deserialize<'de>,
{
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        struct BoundedVisitor<T, const MAX: usize>(PhantomData<T>);

        impl<'de, T: Deserialize<'de>, const MAX: usize> Visitor<'de> for BoundedVisitor<T, MAX> {
            type Value = BoundedVec<T, MAX>;

            fn expecting(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
                write!(f, "a sequence of at most {MAX} items")
            }

            fn visit_seq<A: SeqAccess<'de>>(self, mut seq: A) -> Result<Self::Value, A::Error> {
                let cap = seq.size_hint().unwrap_or(0).min(MAX);
                let mut items = Vec::with_capacity(cap);
                while let Some(item) = seq.next_element()? {
                    if items.len() == MAX {
                        return Err(de::Error::custom(format!("exceeds maximum of {MAX} items")));
                    }
                    items.push(item);
                }
                Ok(BoundedVec(items))
            }
        }

        deserializer.deserialize_seq(BoundedVisitor::<T, MAX>(PhantomData))
    }
}
```

Note how `seq.size_hint().unwrap_or(0).min(MAX)` also prevents a hostile format (like MessagePack or CBOR declaring a 10-million-element array header) from triggering an upfront `Vec::with_capacity` OOM.

## 3. CLI and Message Boundaries

The same `Email::parse` / `NonEmptyText::parse` constructors plug directly into:
- **`clap`:** `#[arg(long, value_parser = Email::parse)]` (or `FromStr` impl delegating to `parse`).
- **Queue/Kafka consumers:** deserialize into a wire DTO, `TryFrom` into a domain command, and route invalid payloads to a dead-letter queue (DLQ) with a structured rejection reason instead of infinitely retrying.
