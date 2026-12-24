# Logging, Errors, and Constant-Time Comparison

## Where secrets leak

| Sink | Typical cause | Fix |
|---|---|---|
| Log line | `{}` / `{:?}` of a request, config, or header map | Redact types; log IDs only |
| Span fields | `#[instrument]` capturing arguments | `skip(...)`, `skip_all`, `fields(...)` with safe values |
| Error message | `format!("bad token {token}")`, `#[error("... {0}")]` on a secret field | Include reason and identifier, not value |
| Panic output | `unwrap`/`expect`/`assert_eq!` on secret-bearing values | Avoid panics on these paths; compare without printing |
| Serialization | Secret struct serialized to JSON for debugging or telemetry | Never serialize secrets; use `#[serde(skip)]` if needed |
| Metrics/traces | Labels containing tokens or URLs with credentials | Strip query strings and userinfo from URLs |

## Tracing instrument example

```rust
use tracing::instrument;

// Before: records the password argument into the span.
// #[instrument]
// fn login(user: &str, password: &str) -> bool { true }

#[instrument(skip(password), fields(user = %user))]
fn login(user: &str, password: &str) -> bool {
    let _ = password;
    true
}
```

## Error type example

```rust
#[derive(Debug, thiserror::Error)]
enum AuthError {
    // Before: #[error("invalid token: {0}")]
    #[error("invalid token for client {client_id}")]
    InvalidToken { client_id: String },
}
```

(If `thiserror` is not a dependency, implement `Display` by hand with the same rule.)

## Constant-time comparison rules

1. Use `subtle::ConstantTimeEq` for MACs, signatures' raw bytes, API keys, CSRF tokens, and session IDs.
2. Do not use `==`, `!=`, `Ord`, `starts_with`, or sorting on secret bytes.
3. `ct_eq` on slices of different lengths returns false; the length check itself is not constant time. Compare fixed-size digests when lengths are secret.
4. Convert `Choice` to `bool` only at the final decision point with `bool::from(...)`; do not branch on intermediate secret-dependent values.
5. For MAC verification, prefer the MAC crate's own `verify` method, which is constant time, over recomputing and comparing by hand.
6. Never branch on, log, or return early with distinguishable errors based on *which* byte differed.

```rust
use subtle::ConstantTimeEq;

fn mac_matches(computed: &[u8; 32], received: &[u8]) -> bool {
    received.len() == 32 && bool::from(computed.as_slice().ct_eq(received))
}
```

## Timing caveats beyond comparison

- Early returns on input length, map lookups keyed by untrusted names, and cache hits can leak information too.
- Uniform error responses ("invalid credentials") avoid telling attackers which part failed.
- Constant-time code can be undone by the compiler in theory; rely on vetted crates (`subtle`, MAC crates) instead of hand-written bitwise tricks.
