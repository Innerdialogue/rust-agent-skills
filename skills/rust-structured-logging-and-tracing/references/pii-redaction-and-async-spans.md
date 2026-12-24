# PII Redaction and Async Spans

## Field Sigils Cheat Sheet

| Syntax | Trait Used | When to Use |
|---|---|---|
| `user_id = %id` | `std::fmt::Display` | Human-readable IDs, UUIDs, status codes, error messages |
| `kind = ?err_kind` | `std::fmt::Debug` | Enums, small structs without `Display` |
| `latency_ms = ms` | Native `tracing::Value` (`u64`, `i64`, `f64`, `bool`, `&str`) | Numbers and booleans — preserves JSON numeric/bool types instead of quoting as strings |
| `field = tracing::field::Empty` | Placeholder | Declare on span creation, populate later via `span.record("field", ...)` |

**Tip:** Logging `latency_ms = elapsed.as_millis() as u64` produces `"latency_ms": 42` in JSON, whereas `latency_ms = %elapsed.as_millis()` produces `"latency_ms": "42"` (a string, breaking numeric queries).

## Redaction Newtype Pattern

Make secrets impossible to leak even if a developer logs a struct with `{:?}`:

```rust
use std::fmt;

#[derive(Clone)]
pub struct Redacted<T>(T);

impl<T> Redacted<T> {
    pub fn new(value: T) -> Self { Self(value) }
    pub fn expose(&self) -> &T { &self.0 }
}

impl<T> fmt::Debug for Redacted<T> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("[REDACTED]")
    }
}

impl<T> fmt::Display for Redacted<T> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("[REDACTED]")
    }
}
```

For cryptographic secrets, prefer the `secrecy` crate (`SecretString`, `SecretBox<T>`), which pairs redacted `Debug` with `zeroize` on drop.

## Fields to Exclude from Logs and Spans

- Passwords, password hashes, API keys, bearer tokens, session cookies, CSRF tokens
- Authorization / Cookie / Set-Cookie headers
- Raw request/response bodies (may contain PII, card data, or megabytes of data)
- Full SQL bind parameters containing user data
- `State<Arc<AppState>>` / DB pools (noisy and meaningless in logs)

## Async Span Hygiene Rules

1. **`#[instrument(skip_all, ...)]` on `async fn`:** Safe — the macro wraps the generated future in `.instrument(span)`.
2. **Manual span in `async` block:** Always use `fut.instrument(span).await`, never `let _g = span.enter(); fut.await;`.
3. **Sync critical section inside `async fn`:** `span.in_scope(|| sync_work())` is safe because the guard is dropped before any `.await`.
4. **Spawning tasks (`tokio::spawn`):** Spawned tasks do **not** inherit the current span automatically. Always attach one:
   ```rust
   use tracing::{Instrument, Span};
   tokio::spawn(handle_event(ev).instrument(Span::current()));
   ```
5. **`tokio::task::spawn_blocking`:** Capture `let span = Span::current();` and run `span.in_scope(|| blocking_fn())` inside the closure.
