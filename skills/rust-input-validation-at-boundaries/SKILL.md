---
name: rust-input-validation-at-boundaries
description: Enforce parse-don't-validate at Rust HTTP, CLI, and message boundaries by converting untrusted wire DTOs into validated domain newtypes via TryFrom, applying payload size/depth/collection limits, normalizing inputs before checks, and returning structured 400/422 errors without leaking internal parser details. Use when designing or auditing API request parsing, deserialization boundaries, or input validation in Rust services.
---

# Rust Input Validation at Boundaries

## Overview

Validation that returns `Result<(), Error>` and leaves raw `String` or `i64` values flowing through the codebase forces every downstream function to re-check invariants or silently assume them. **Parse, don't validate:** convert untrusted wire payloads into validated domain types once at the system boundary so invalid states are unrepresentable internally.

**Core principle:** enforce size and depth limits before deserializing, normalize before validating, construct private-field domain newtypes via `TryFrom`, and return sanitized, structured `400`/`422` responses.

## When to Use

- Designing HTTP (`axum`, `actix-web`), gRPC, CLI (`clap`), or queue/event consumers that accept untrusted input.
- Refactoring handlers or domain functions that repeatedly check `if email.is_empty()`, `if limit > 100`, or pass raw `String` IDs across modules.
- Fixing vulnerabilities from oversized bodies, deeply nested JSON, unbounded `Vec` allocations, or leaking raw `serde_json` error paths to clients.

**When NOT to use:**
- Pure `serde` attribute/versioning mechanics without boundary invariants (use `rust-serde-serialization-patterns`).
- Authentication, password hashing, or RBAC checks (use `rust-auth-and-session-security`).

## Boundary Rules

1. **Enforce transport limits before deserializing.** Cap request body size (`DefaultBodyLimit` / `RequestBodyLimitLayer`), query/header lengths, and collection sizes so hostile payloads fail fast with `413 Payload Too Large` or `400 Bad Request` before allocating.
2. **Separate wire DTOs from domain types.** Deserialize untrusted input into a plain `*Request` / `*Dto` struct at the edge, then convert via `TryFrom<Dto> for DomainCmd` into types with private fields. Never derive `Deserialize` directly onto an invariant-bearing domain struct unless its `Deserialize` impl delegates to the same smart constructor.
3. **Normalize before checking.** Trim surrounding whitespace, normalize Unicode (e.g. NFC) and ASCII case (emails, slugs, currency codes), and reject control characters / NUL bytes *before* length, regex, or uniqueness checks so validation and persistence agree.
4. **Bound every collection and nesting depth.** Reject oversized `Vec`/`HashMap` inputs during deserialization (custom visitor or bounded wrapper) and keep `serde_json`'s recursion limit enabled (never `disable_recursion_limit`).
5. **Accumulate field errors for semantic failures.** Return `400 Bad Request` for malformed syntax/framing/missing content-type and `422 Unprocessable Entity` with a structured field-error list for syntactically valid payloads that violate domain rules.
6. **Never leak internal parser details.** Map `JsonRejection` / `serde_json::Error` to generic client messages; log the full technical cause server-side at `debug`/`warn`.

## Before / After Patterns

### 1. Wire DTO to Validated Domain Newtype

```rust
// BEFORE: raw primitives leak into domain logic; every layer re-validates or forgets.
#[derive(serde::Deserialize)]
pub struct CreateUserRequest {
    pub email: String,
    pub display_name: String,
    pub tags: Vec<String>,
}

pub async fn create_user(req: CreateUserRequest) -> Result<(), AppError> {
    if !req.email.contains('@') { return Err(AppError::BadRequest); }
    // Downstream still receives plain `String` and `Vec<String>`.
    service::register(req.email, req.display_name, req.tags).await
}
```

```rust
// AFTER: normalize + parse once at the boundary; domain types make invalid states unrepresentable.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Email(String); // private field: only constructible via `parse`

impl Email {
    pub fn parse(raw: &str) -> Result<Self, &'static str> {
        let normalized = raw.trim().to_ascii_lowercase();
        if normalized.len() > 254 || normalized.bytes().any(|b| b.is_ascii_control()) {
            return Err("invalid email format");
        }
        let Some((local, domain)) = normalized.split_once('@') else {
            return Err("invalid email format");
        };
        if local.is_empty() || domain.is_empty() || !domain.contains('.') || domain.contains('@') {
            return Err("invalid email format");
        }
        Ok(Self(normalized))
    }

    pub fn as_str(&self) -> &str { &self.0 }
}

#[derive(serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CreateUserDto {
    email: String,
    display_name: String,
    #[serde(default)]
    tags: Vec<String>,
}

pub struct CreateUserCmd {
    pub email: Email,
    pub display_name: DisplayName,
    pub tags: BoundedTags,
}

impl TryFrom<CreateUserDto> for CreateUserCmd {
    type Error = Vec<FieldError>;

    fn try_from(dto: CreateUserDto) -> Result<Self, Self::Error> {
        let mut errors = Vec::new();
        let email = Email::parse(&dto.email).map_err(|msg| errors.push(FieldError::new("email", msg))).ok();
        let display_name = DisplayName::parse(&dto.display_name)
            .map_err(|msg| errors.push(FieldError::new("display_name", msg))).ok();
        let tags = BoundedTags::parse(dto.tags)
            .map_err(|msg| errors.push(FieldError::new("tags", msg))).ok();

        match (email, display_name, tags) {
            (Some(email), Some(display_name), Some(tags)) => Ok(Self { email, display_name, tags }),
            _ => Err(errors),
        }
    }
}
```

### 2. Body Limits and Sanitized 400/422 Responses in `axum`

```rust
// BEFORE: default/disabled body limit and raw axum::Json rejection leaks serde field/type internals.
let app = axum::Router::new()
    .route("/users", axum::routing::post(create_user))
    .layer(axum::extract::DefaultBodyLimit::disable()); // OOM risk
```

```rust
// AFTER: explicit byte cap + custom extractor returning sanitized 400 / structured 422.
use axum::{Router, extract::DefaultBodyLimit, routing::post};

const MAX_JSON_BODY_BYTES: usize = 64 * 1024; // 64 KiB per endpoint budget

let app = Router::new()
    .route("/users", post(create_user))
    .layer(DefaultBodyLimit::max(MAX_JSON_BODY_BYTES));
```

Full extractor, bounded `Vec` deserializer, and RFC 9457 Problem Details implementation: [references/boundary-validation-patterns.md](references/boundary-validation-patterns.md).

Limits and normalization checklist across HTTP, JSON, query params, CLI, and queues: [references/limits-and-normalization-checklist.md](references/limits-and-normalization-checklist.md).

## Common Anti-Patterns

| Anti-Pattern | Failure Mode | Fix |
|---|---|---|
| `fn validate(req: &Dto) -> Result<()>` followed by passing `Dto` downstream | Callers can skip `validate()` or mutate fields later | Convert `Dto` into private-field domain types via `TryFrom` |
| Checking `s.len()` before `s.trim()` / normalization | Whitespace-padded or non-canonical duplicates bypass checks | Normalize first, then validate the normalized value |
| Returning `err.to_string()` from `serde_json` or `axum::Json` directly | Exposes internal Rust struct/enum names, variant lists, and field paths | Map parser errors to generic `400` messages; log details server-side |
| `DefaultBodyLimit::disable()` globally for one upload route | Exposes every JSON endpoint to memory-exhaustion DoS | Keep a small global limit; raise it only on the dedicated upload route |
| Checking `vec.len() <= MAX` only *after* `serde` deserializes `Vec<T>` | Attacker allocates millions of elements before your check runs | Enforce the cap inside a custom `Deserialize` visitor or streaming limit |
| Validating with permissive regexes or unbounded backtracking | ReDoS or subtle multiline `^`/`$` bypasses | Use structural parsing or linear-time `regex` crate with explicit length caps first |

## Stop Rules

Stop and ask the user before proceeding if:
- **Unknown fields policy is ambiguous:** `#[serde(deny_unknown_fields)]` can break rolling upgrades or forward-compatible clients; confirm whether the API contract is strict or ignores unknown fields.
- **Error response schema is already standardized:** Check whether the codebase uses RFC 9457 (`application/problem+json`), a custom `{ error: { code, fields } }` envelope, or gRPC `FieldViolation` before inventing a new shape.
- **Normalization changes user-visible semantics:** Confirm whether case folding, Unicode normalization (NFC vs NFKC), or whitespace collapsing is allowed for a field (e.g. usernames vs passwords — never trim or normalize passwords).
- **Large payload routes exist:** Confirm per-route size budgets for file uploads or batch endpoints rather than guessing a global cap.

## Verification Checklist

- [ ] Every external entry point deserializes into a wire DTO and converts into validated domain types before calling business logic
- [ ] Domain newtypes keep inner fields private so invalid values cannot be constructed outside their module
- [ ] Explicit body size, collection length, and nesting depth limits are enforced at the edge
- [ ] Inputs are normalized before validation (and secrets/passwords are never mutated by normalization)
- [ ] Malformed syntax returns `400` without leaking internal Rust/serde paths; semantic failures return structured `422` field errors
- [ ] Tests cover empty strings, whitespace-only strings, control chars, boundary lengths (`max`, `max + 1`), oversized bodies, and unknown fields
