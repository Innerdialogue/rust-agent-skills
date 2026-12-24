# Enum Tagging Modes & Wire Versioning Reference

## 1. Serde Enum Tagging Comparison

| Mode | Attribute | JSON Example | Pros | Pitfalls |
|---|---|---|---|---|
| **Externally tagged** (default) | *(none)* | `{"OrderCreated": {"id": "1"}}` | Fast, zero-buffering, works with all variants | Awkward in OpenAPI/TypeScript; key name varies per variant |
| **Internally tagged** | `#[serde(tag = "type")]` | `{"type": "order_created", "id": "1"}` | Clean, flat JSON; great for JSON APIs | Cannot wrap tuple variants or primitives; buffers fields into `Content` before dispatching |
| **Adjacently tagged** | `#[serde(tag = "type", content = "data")]` | `{"type": "order_created", "data": {"id": "1"}}` | Works with struct, tuple, and unit variants; clean TypeScript discriminated unions | Slightly more nesting than internal tagging |
| **Untagged** | `#[serde(untagged)]` | `{"id": "1"}` | Matches legacy polymorphic schemas without a discriminator | Tries variants in declaration order; terrible error messages; buffers input; incompatible with `deny_unknown_fields` |

### Recommendation

- **New JSON APIs you control:** prefer **adjacently tagged** (`tag = "type", content = "data"`) when variants include primitives/tuples/unit variants, or **internally tagged** (`tag = "type"`) when all variants are structs.
- **External webhooks you don't control:** only use `#[serde(untagged)]` if the sender omits a discriminator field, and order the most specific variants (most required fields) **first**.

---

## 2. Wire Versioning Without Duplicating Business Logic

Keep one domain type and multiple thin versioned DTOs:

```rust
pub mod wire {
    use serde::Deserialize;

    #[derive(Deserialize)]
    #[serde(rename_all = "camelCase")]
    pub struct OrderV1 {
        pub amount_cents: i64,
    }

    #[derive(Deserialize)]
    #[serde(rename_all = "camelCase")]
    pub struct OrderV2 {
        pub amount_cents: i64,
        pub currency: String,
    }
}

pub struct OrderCommand {
    pub amount_cents: i64,
    pub currency: CurrencyCode,
}

impl From<wire::OrderV1> for OrderCommand {
    fn from(v1: wire::OrderV1) -> Self {
        Self {
            amount_cents: v1.amount_cents,
            currency: CurrencyCode::USD, // default assumed by v1
        }
    }
}
```

### Forward-Compatibility Rules

- **Inbound requests you own:** `deny_unknown_fields` catches client typos early, but only when your API versioning policy treats new fields as a new schema/version. If older servers must tolerate newer clients during rolling deploys, omit `deny_unknown_fields`.
- **Outbound API responses you consume:** **never** use `deny_unknown_fields`, and add an `#[serde(other)] Unknown` variant on simple string enums so new upstream enum values do not crash deserialization.
