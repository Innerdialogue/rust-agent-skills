---
name: rust-serde-serialization-patterns
description: Write safe, maintainable Serde serialization and deserialization in Rust. Use when designing wire DTOs separate from domain types, choosing enum tagging attributes (rename_all, deny_unknown_fields, tag, content), handling absent vs null patch fields (Option<Option<T>>), writing panic-free custom Deserialize implementations, or avoiding serde_json pitfalls (untagged enums, large integers, map keys, RawValue passthrough).
---

# Rust Serde Serialization Patterns

Keep external wire formats decoupled from internal domain models, make schema evolution explicit, and eliminate panics or silent precision loss during serialization and deserialization.

**Core principle:** `Serialize` and `Deserialize` belong on **wire DTOs**, not on core domain structs. Separate wire representation from domain invariants so API changes do not break internal types and refactors do not silently break JSON contracts.

## When to Use (and When Not To)

- **Use this skill** when defining JSON/YAML/TOML request or response structs, versioning API payloads, choosing enum tagging strategies, writing custom `Serialize`/`Deserialize` impls, handling `PATCH` nullability, or debugging `serde_json` edge cases.
- **Do not use this skill** for:
  - HTTP routing, extractors, or status code mapping (use an Axum service design skill).
  - Domain validation architecture beyond Serde parsing (use an input validation skill).

## Imperative Rules

1. **Separate wire DTOs from domain types.** Annotate versioned wire structs (`CreateOrderV1`, `OrderResponseV1`) with `#[serde(...)]` and convert via `TryFrom<Dto>` / `From<Domain>`. Never slap `#[derive(Serialize, Deserialize)]` onto database rows or domain models that carry invariants.
2. **Make wire naming and unknown-field policy explicit.** Always set `#[serde(rename_all = "camelCase")]` (or `"snake_case"`) on DTOs instead of relying on Rust field names. Use `#[serde(deny_unknown_fields)]` on strict inbound request/config structs; omit it on outbound-client response structs so upstream additive fields do not break your client.
3. **Prefer adjacently or internally tagged enums over `#[serde(untagged)]`.** Use `#[serde(tag = "type", content = "data")]` (adjacent) or `#[serde(tag = "type")]` (internal) so deserialization is deterministic and error messages name the failing variant.
4. **Never panic inside custom `Deserialize` or `Serialize` impls.** Reject invalid data with `D::Error::custom(...)` or `serde::de::Error::invalid_value(...)`; never call `.unwrap()`, `.expect()`, or slice-index unchecked input.
5. **Model `PATCH` three-state fields (absent vs `null` vs value) with `Option<Option<T>>`** and a dedicated `deserialize_with` helper so omitting a field does not accidentally clear it to `NULL`.
6. **Guard against `serde_json` data-model limits.** Serialize 64-bit IDs/snowflakes as strings for JS clients, never use `f64` for currency, never use non-string keys in `HashMap<K, V>` for JSON, and use `Box<serde_json::value::RawValue>` when forwarding opaque JSON payloads without full re-parsing.

## Concrete Before / After Patterns

### 1. Decouple versioned wire DTOs from domain models

**Before** — deriving Serde directly on a domain struct couples internal refactors to the wire format and bypasses invariants:

```rust
#[derive(serde::Serialize, serde::Deserialize)]
pub struct User {
    pub id: u64,
    pub email: String,        // arbitrary unvalidated string accepted!
    pub password_hash: String, // accidental leak if serialized in a response!
}
```

**After** — explicit inbound/outbound DTOs converted at the boundary:

```rust
use serde::{Deserialize, Serialize};

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct CreateUserRequestV1 {
    pub email: String,
    pub display_name: String,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct UserResponseV1 {
    pub id: String, // stringified u64/Uuid safe for JS consumers
    pub email: String,
    pub display_name: String,
}
```

### 2. Explicit enum tagging instead of `#[serde(untagged)]`

**Before** — `untagged` hides variant errors behind `data did not match any variant of untagged enum` and depends on variant order:

```rust
#[derive(serde::Deserialize)]
#[serde(untagged)]
pub enum Event {
    OrderCreated { order_id: String },
    OrderCancelled { order_id: String, reason: String }, // unreachable if put after OrderCreated!
}
```

**After** — adjacently tagged enum with explicit discriminator, safe across all variants (including tuple and unit variants):

```rust
#[derive(Debug, serde::Serialize, serde::Deserialize)]
#[serde(tag = "type", content = "payload", rename_all = "snake_case")]
pub enum EventV1 {
    OrderCreated { order_id: String },
    OrderCancelled { order_id: String, reason: String },
    Heartbeat,
}
```

### 3. Three-state `PATCH` fields: absent vs `null` vs value

**Before** — `Option<String>` cannot distinguish `{}` (leave unchanged) from `{"nickname": null}` (clear field):

```rust
#[derive(serde::Deserialize)]
pub struct PatchProfile {
    pub nickname: Option<String>, // both {} and {"nickname": null} become None!
}
```

**After** — `Option<Option<T>>` distinguishes all three states:

```rust
use serde::{Deserialize, Deserializer};

fn deserialize_some<'de, T, D>(deserializer: D) -> Result<Option<T>, D::Error>
where
    T: Deserialize<'de>,
    D: Deserializer<'de>,
{
    Deserialize::deserialize(deserializer).map(Some)
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct PatchProfileV1 {
    /// None = field absent (do not change)
    /// Some(None) = field explicitly set to null (clear)
    /// Some(Some(v)) = update to v
    #[serde(default, deserialize_with = "deserialize_some")]
    pub nickname: Option<Option<String>>,
}
```

### 4. Panic-free custom `Deserialize` returning `serde::de::Error`

**Before** — panicking on unexpected input crashes the request worker:

```rust
fn parse_currency(s: &str) -> CurrencyCode {
    assert_eq!(s.len(), 3); // PANIC on malformed untrusted JSON!
    CurrencyCode(s.as_bytes().try_into().unwrap())
}
```

**After** — return a structured `serde::de::Error`:

```rust
use serde::{de, Deserialize, Deserializer};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CurrencyCode([u8; 3]);

impl<'de> Deserialize<'de> for CurrencyCode {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        let s = <&str>::deserialize(deserializer)?;
        let bytes = s.as_bytes();
        if bytes.len() != 3 || !bytes.iter().all(|b| b.is_ascii_uppercase()) {
            return Err(de::Error::invalid_value(
                de::Unexpected::Str(s),
                &"a 3-letter uppercase ISO-4217 currency code",
            ));
        }
        Ok(Self([bytes[0], bytes[1], bytes[2]]))
    }
}
```

Details on enum tagging modes and wire versioning: [references/enum-tagging-and-wire-versioning.md](references/enum-tagging-and-wire-versioning.md).
Details on custom `Visitor` impls and `serde_json` pitfalls (`RawValue`, precision, map keys): [references/custom-serde-and-json-pitfalls.md](references/custom-serde-and-json-pitfalls.md).

## Common Anti-Patterns

- **Putting `#[serde(deny_unknown_fields)]` on third-party API response DTOs.** Breaks your client the moment the upstream provider adds a new optional JSON field.
- **Combining `#[serde(flatten)]` with `#[serde(deny_unknown_fields)]` or large structs.** `flatten` buffers into an intermediate `Content` map (hurting performance and breaking `deny_unknown_fields` / zero-copy borrowing).
- **Using `f64` for monetary amounts.** Loses exact decimal representation (`0.1 + 0.2 != 0.3`); use integer minor units (e.g., `cents: i64`) or `rust_decimal::Decimal` serialized as a string.
- **Using `HashMap<i64, V>` or `HashMap<StructKey, V>` with `serde_json`.** Fails at runtime (`key must be a string`) unless serialized as a string key or a list of `{ key, value }` pairs.
- **Exposing internal `#[derive(Serialize)]` structs containing secrets.** Always use dedicated response DTOs so adding a `secret_token` field to a domain struct can never leak over HTTP.

## Stop Rules

Stop and ask the user before proceeding when:

- **Wire format compatibility is at stake:** changing enum tagging (`untagged` -> `tag = "type"`), renaming fields, or adding `deny_unknown_fields` to an existing public endpoint is a breaking wire change; confirm versioning strategy (`V2` DTO or feature flag) first.
- **Numeric representation for external JS/JSON clients:** confirm whether 64-bit IDs or decimal amounts must serialize as JSON strings or numbers under the existing API contract.

## Verification Checklist

- [ ] Wire DTOs are separate from domain/database structs with explicit `TryFrom`/`From` conversions
- [ ] `rename_all` is explicit on every wire DTO; `deny_unknown_fields` is used on strict inbound configs/requests and omitted on tolerant external response DTOs
- [ ] Enums use explicit `tag` (or `tag` + `content`) rather than `untagged` unless constrained by a legacy external schema
- [ ] Custom `Deserialize` / `Serialize` implementations never panic on malformed input
- [ ] Three-state `PATCH` fields use `Option<Option<T>>` with `deserialize_some`
- [ ] Round-trip and malformed-input unit tests cover every custom serializer/deserializer and enum variant
