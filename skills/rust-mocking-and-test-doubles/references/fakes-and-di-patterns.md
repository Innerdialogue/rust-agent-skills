# Fakes and Dependency Injection Patterns in Rust

## Choosing the Lightest DI Mechanism

| Situation | Recommended Pattern | Why |
|---|---|---|
| Pure domain logic | No DI — pass data in, return data out | Zero traits, zero mocks, fastest tests |
| Single callback (clock, UUID, RNG) | `fn() -> T` or `Arc<dyn Fn() -> T + Send + Sync>` | Avoids creating a single-method trait |
| I/O boundary (HTTP, DB, mailer) | `Arc<dyn BoundaryTrait>` | Keeps struct signatures concrete; dynamic dispatch cost is noise next to I/O |
| Hot-path abstraction (compression, codec) | Generic with default: `struct Pipe<C = ZstdCodec>` | Zero-cost static dispatch without forcing callers to name the default type |
| HTTP client testing | Local stub HTTP server (e.g., `wiremock` / loopback `TcpListener`) | Exercises real serialization, headers, status codes, and timeouts |

## Pattern: Functional Core, Imperative Shell

Before inventing a trait, split pure decision logic from I/O:

```rust
// Pure core — tested directly with plain values, zero fakes needed
pub fn decide_retry(status: u16, attempt: u32) -> RetryDecision {
    match status {
        429 | 500..=599 if attempt < 3 => RetryDecision::RetryAfter(backoff(attempt)),
        _ => RetryDecision::Stop,
    }
}

// Thin imperative shell — only calls the boundary and delegates decisions to the core
```

## Pattern: Injectable Clock Without Trait Bloat

```rust
use std::time::{Duration, SystemTime};

pub struct TokenValidator {
    now: fn() -> SystemTime,
}

impl TokenValidator {
    pub fn new() -> Self {
        Self { now: SystemTime::now }
    }

    #[cfg(test)]
    pub fn with_clock(now: fn() -> SystemTime) -> Self {
        Self { now }
    }

    pub fn is_expired(&self, expires_at: SystemTime) -> bool {
        (self.now)() >= expires_at
    }
}
```
