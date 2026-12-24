# Tower Middleware Ordering Reference

## `ServiceBuilder` Execution Flow

```text
Inbound Request
   │
   ▼
[1] TraceLayer / RequestIdLayer      (outermost: sees every request, even 429/503/408)
   │
   ▼
[2] HandleErrorLayer                 (converts BoxError from [3]–[5] into HTTP status codes)
   │
   ▼
[3] LoadShedLayer                    (checks readiness of [4]; returns Overloaded -> 503 fast)
   │
   ▼
[4] ConcurrencyLimitLayer            (caps simultaneous in-flight requests)
   │
   ▼
[5] TimeoutLayer                     (cancels slow handlers -> Elapsed -> 408/504)
   │
   ▼
[6] DefaultBodyLimit                 (caps request payload bytes -> 413)
   │
   ▼
[7] Per-Key Rate Limiter             (enforces quota -> 429 + Retry-After)
   │
   ▼
[8] Auth / RBAC Middleware           (validates JWT/session)
   │
   ▼
[9] Route Handler                    (innermost business logic)
   │
   ▼
Outbound Response (unwinds [9] -> [1])
```

## Why Each Position Matters

- **`TraceLayer` at [1]:** If placed inside `LoadShedLayer` or rate limiting, `503`/`429` rejections vanish from logs and metrics, hiding DDoS or capacity exhaustion.
- **`HandleErrorLayer` directly outside `LoadShedLayer` / `TimeoutLayer`:** `axum::Router` requires services with `Error = Infallible`. Placing `HandleErrorLayer` above all fallible Tower layers converts `Elapsed` and `Overloaded` cleanly in one place.
- **`LoadShedLayer` directly outside `ConcurrencyLimitLayer`:** `LoadShedLayer` polls the inner service's `poll_ready`. When `ConcurrencyLimitLayer` is full, `poll_ready` returns `Pending`, and `LoadShedLayer` immediately rejects with `Overloaded` (`503`) instead of queuing.
- **`TimeoutLayer` vs `tower_http::timeout::TimeoutLayer`:** `tower_http::timeout::TimeoutLayer::with_status_code(StatusCode::REQUEST_TIMEOUT, dur)` is infallible and doesn't require `HandleErrorLayer` when you only need a timeout without `LoadShedLayer`.
- **Rate limiter before expensive auth (e.g. Argon2) on login routes:** Put an IP-keyed rate limiter *before* password verification so attackers cannot exhaust CPU with Argon2 hashing. For authenticated APIs, run cheap JWT verification first and apply a second per-tenant rate limiter afterward.

## `axum::Router::layer` vs `ServiceBuilder` Pitfall

```rust
// On Router directly, the LAST .layer() runs FIRST on requests:
Router::new()
    .route("/", get(handler))
    .layer(inner_layer)  // runs 2nd on request
    .layer(outer_layer); // runs 1st on request

// With ServiceBuilder, the FIRST .layer() runs FIRST on requests (top-to-bottom):
let stack = ServiceBuilder::new()
    .layer(outer_layer)  // runs 1st on request
    .layer(inner_layer); // runs 2nd on request
```
