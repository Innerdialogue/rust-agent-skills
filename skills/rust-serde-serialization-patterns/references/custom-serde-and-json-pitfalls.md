# Custom Serde & `serde_json` Pitfalls Reference

## 1. Borrowing vs Owned Strings in Custom `Deserialize`

Using `<&str>::deserialize(deserializer)` fails when the JSON input contains escape sequences (e.g., `"USD\u0020"`) or comes from a streaming `Read` source (`serde_json::from_reader`).

For general-purpose custom deserialization that works with both `from_str` and `from_reader`, use `Cow<'de, str>` or a `Visitor`:

```rust
use std::borrow::Cow;
use serde::{de, Deserialize, Deserializer};

pub fn deserialize_trimmed_non_empty<'de, D>(deserializer: D) -> Result<String, D::Error>
where
    D: Deserializer<'de>,
{
    let raw = Cow::<'de, str>::deserialize(deserializer)?;
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err(de::Error::custom("string must not be empty or whitespace"));
    }
    Ok(trimmed.to_owned())
}
```

---

## 2. `serde_json` Pitfalls Checklist

| Pitfall | What Goes Wrong | Fix |
|---|---|---|
| **64-bit integers in JS clients** | JavaScript `Number` loses integer precision above `2^53 - 1` (`9_007_199_254_740_991`) | Serialize `u64`/`i64` IDs as strings (`serde_with::DisplayFromStr` or custom helper) |
| **Floating-point money** | `f64` introduces rounding drift and `NaN`/`Infinity` (which fail JSON serialization) | Use integer minor units (`i64`) or `rust_decimal::Decimal` with string serde |
| **`arbitrary_precision` feature** | Enabling `serde_json/arbitrary_precision` changes `serde_json::Number` internals across the workspace (Cargo feature unification!) and breaks `#[serde(untagged)]` / `#[serde(flatten)]` edge cases | Avoid enabling `arbitrary_precision` unless strictly required; prefer string-encoded decimals |
| **Non-string JSON map keys** | `HashMap<Uuid, V>` works (serializes as string), but `HashMap<(i32, i32), V>` or `HashMap<Struct, V>` fails with `key must be a string` | Serialize as `Vec<Entry>` or stringify the key explicitly |
| **Unnecessary full parse/re-serialize** | Parsing a large opaque payload into `serde_json::Value` allocates a tree of `Map`/`Vec`/`String` | Use `Box<serde_json::value::RawValue>` (with `serde_json/raw_value`) for zero-copy passthrough |

---

## 3. Zero-Copy Opaque Payload Passthrough with `RawValue`

Enable the `raw_value` feature on `serde_json`:

```toml
[dependencies]
serde_json = { version = "1", features = ["raw_value"] }
```

```rust
use serde::{Deserialize, Serialize};
use serde_json::value::RawValue;

#[derive(Debug, Deserialize, Serialize)]
pub struct WebhookEnvelope {
    pub event_type: String,
    /// Validated as syntactically valid JSON, kept verbatim without allocating a Value tree.
    pub payload: Box<RawValue>,
}
```

This validates JSON syntax while preserving exact key ordering, numeric formatting, and avoiding intermediate `serde_json::Value` allocations—ideal for webhook signature verification, audit logging, or event forwarding.
