---
name: rust-rate-limiting-and-middleware
description: Configure Tower middleware stacks in Rust with correct ServiceBuilder ordering, per-key rate limiting (governor / tower_governor), concurrency limits, request timeouts with HandleErrorLayer, load shedding, trusted proxy IP extraction, and bounded rate-limiter memory cleanup. Use when hardening axum or tonic services against overload, slowloris, or abusive clients.
---

# Rust Rate Limiting and Middleware

## Overview

Tower layers compose cleanly, but wrong ordering silently breaks error handling, lets rejected traffic bypass tracing, or queues requests until memory runs out. Similarly, naive per-IP rate limiters are trivially bypassed via spoofed `X-Forwarded-For` headers and leak memory under rotating IPs.

**Core principle:** stack middleware outer-to-inner with `ServiceBuilder`, pair fallible layers with `HandleErrorLayer`, shed load instead of queuing forever, extract client keys only from trusted hops, and prune keyed rate-limiter state on a schedule.

## When to Use

- Adding rate limiting, concurrency caps, request timeouts, or load shedding to an `axum` or `tonic` service.
- Auditing Tower `ServiceBuilder` layer ordering or `HandleErrorLayer` placement.
- Fixing memory leaks in per-key `governor` rate limiters or spoofable IP extraction behind a load balancer.

**When NOT to use:**
- Outbound HTTP client retries and timeouts (use `rust-http-client-resilience`).
- Request body parsing and domain validation (use `rust-input-validation-at-boundaries`).

## Core Rules

1. **Remember `ServiceBuilder` runs top-to-bottom on requests and bottom-to-top on responses.** Unlike repeated `.layer()` calls on `axum::Router` (which apply bottom-to-top), `ServiceBuilder::new().layer(A).layer(B)` executes `A` first on inbound requests. Prefer `ServiceBuilder` so the reading order matches execution order.
2. **Put observability outermost, cheap protection next, expensive work innermost.** Typical order: Request ID / `TraceLayer` -> `HandleErrorLayer` + `LoadShedLayer` + `ConcurrencyLimitLayer` -> `TimeoutLayer` -> Body size limit -> Per-key rate limiter -> Auth -> Handler.
3. **Wrap fallible Tower layers with `HandleErrorLayer`.** `tower::timeout::TimeoutLayer` and `tower::load_shed::LoadShedLayer` produce `BoxError`, which `axum::Router` requires converting to `Infallible` via `HandleErrorLayer` (returning `408`/`504` for timeout and `503` for overload).
4. **Shed load instead of queuing unboundedly.** Pair `ConcurrencyLimitLayer` with `LoadShedLayer` (outside it) so excess requests fail fast with `503 Service Unavailable` instead of piling up in memory and timing out later.
5. **Never blindly trust `X-Forwarded-For`.** Any client can send `X-Forwarded-For: 1.2.3.4` to bypass IP limits. Use `ConnectInfo<SocketAddr>` directly when exposed to the internet, or parse the right-most untrusted hop *only* when the immediate peer IP belongs to an explicit trusted-proxy CIDR list. For authenticated APIs, prefer keying on authenticated `tenant_id` / `api_key_id`.
6. **Prune keyed rate-limiter maps to prevent OOM.** A keyed `governor::RateLimiter` retains entries for every distinct key ever seen unless pruned. Spawn a periodic background task calling `limiter.retain_recent(); limiter.shrink_to_fit();` (or use a bounded LRU/TTL store).

## Before / After Patterns

### 1. Ordered `ServiceBuilder` Stack with `HandleErrorLayer`

```rust
// BEFORE: repeated Router::layer() calls in confusing reverse order; no load shedding;
// missing HandleErrorLayer causes compile error or swallows overload status.
let app = Router::new()
    .route("/items", get(list_items))
    .layer(ConcurrencyLimitLayer::new(100)) // queues forever without LoadShedLayer!
    .layer(TraceLayer::new_for_http());
```

```rust
// AFTER: explicit top-to-bottom ServiceBuilder order; fast 503 load shedding + 408 timeout.
use axum::{
    BoxError, Router,
    error_handling::HandleErrorLayer,
    extract::DefaultBodyLimit,
    http::StatusCode,
    routing::get,
};
use std::time::Duration;
use tower::{
    ServiceBuilder,
    limit::ConcurrencyLimitLayer,
    load_shed::LoadShedLayer,
    timeout::TimeoutLayer,
};
use tower_http::trace::TraceLayer;

async fn handle_middleware_error(err: BoxError) -> (StatusCode, &'static str) {
    if err.is::<tower::timeout::error::Elapsed>() {
        (StatusCode::REQUEST_TIMEOUT, "request timed out")
    } else if err.is::<tower::load_shed::error::Overloaded>() {
        (StatusCode::SERVICE_UNAVAILABLE, "service overloaded, try again later")
    } else {
        tracing::error!(error = %err, "unhandled middleware error");
        (StatusCode::INTERNAL_SERVER_ERROR, "internal server error")
    }
}

let middleware = ServiceBuilder::new()
    // 1. Outermost: every request (including 503/408/429) is traced.
    .layer(TraceLayer::new_for_http())
    // 2. Convert fallible Tower errors (LoadShed, Timeout) into HTTP responses.
    .layer(HandleErrorLayer::new(handle_middleware_error))
    // 3. Reject immediately with 503 when ConcurrencyLimitLayer below is saturated.
    .layer(LoadShedLayer::new())
    .layer(ConcurrencyLimitLayer::new(256))
    // 4. Hard upper bound on handler duration.
    .layer(TimeoutLayer::new(Duration::from_secs(15)))
    // 5. Cap request body size before JSON extraction.
    .layer(DefaultBodyLimit::max(64 * 1024));

let app = Router::new()
    .route("/items", get(list_items))
    .layer(middleware);
```

### 2. Per-Key `governor` Rate Limiter with Memory Pruning

```rust
// BEFORE: keyed DashMap/governor grows forever under IP-rotation or DDoS -> OOM.
let limiter = Arc::new(governor::RateLimiter::<IpAddr, _, _>::keyed(quota));
// Never pruned!
```

```rust
// AFTER: periodic retain_recent() + shrink_to_fit() bounds memory cleanly.
use governor::{Quota, RateLimiter, clock::DefaultClock, state::keyed::DefaultKeyedStateStore};
use std::{net::IpAddr, num::NonZeroU32, sync::Arc, time::Duration};

pub type KeyedLimiter = RateLimiter<IpAddr, DefaultKeyedStateStore<IpAddr>, DefaultClock>;

pub fn new_keyed_limiter(per_second: u32, burst: u32) -> Arc<KeyedLimiter> {
    let quota = Quota::per_second(NonZeroU32::new(per_second).expect("non-zero rate"))
        .allow_burst(NonZeroU32::new(burst).expect("non-zero burst"));
    let limiter = Arc::new(RateLimiter::keyed(quota));

    // Background eviction task prevents unbounded map growth.
    let weak = Arc::downgrade(&limiter);
    tokio::spawn(async move {
        let mut interval = tokio::time::interval(Duration::from_secs(60));
        loop {
            interval.tick().await;
            let Some(lim) = weak.upgrade() else { break };
            lim.retain_recent();
            lim.shrink_to_fit();
        }
    });

    limiter
}
```

Detailed `ServiceBuilder` request/response flow and layer placement guide: [references/tower-layer-ordering.md](references/tower-layer-ordering.md).

Trusted proxy IP extraction, `429` + `Retry-After` responses, and distributed vs in-memory rate-limiting trade-offs: [references/rate-limiter-keys-and-memory.md](references/rate-limiter-keys-and-memory.md).

## Common Anti-Patterns

| Anti-Pattern | Failure Mode | Fix |
|---|---|---|
| Stacking `.layer()` directly on `Router` without realizing it runs bottom-to-top | Auth runs before rate limit, or `TraceLayer` misses rejected requests | Compose layers in one `tower::ServiceBuilder` (top-to-bottom) |
| `ConcurrencyLimitLayer` without `LoadShedLayer` | Excess requests queue indefinitely until timeout or OOM | Place `LoadShedLayer` immediately above `ConcurrencyLimitLayer` |
| Reading `X-Forwarded-For`'s first IP unconditionally | Any caller spoofs `X-Forwarded-For` to bypass rate limits | Verify peer `ConnectInfo<SocketAddr>` is a trusted proxy; walk from the right |
| Keyed `governor::RateLimiter` without periodic pruning | Unbounded heap growth under botnets / IPv6 rotation | Run `retain_recent()` + `shrink_to_fit()` on an interval (and bound key cardinality) |
| Applying a single global rate limit to all tenants | One noisy neighbor starves every other tenant | Key by authenticated tenant/API key (with a separate outer IP limit for unauthenticated routes) |
| Holding a `BufferLayer` with huge capacity in front of a slow backend | Masks overload until memory spikes and latency balloons | Keep buffer small or shed load early with `503` |

## Stop Rules

Stop and ask the user before proceeding if:
- **Deployment topology / reverse proxy setup is unknown:** Confirm whether the service sits behind Cloudflare, AWS ALB, Nginx, or direct internet before deciding how client IPs are extracted.
- **Multi-replica consistency is required:** In-memory `governor` limits are per-pod; confirm whether approximate per-pod limits are acceptable or if a shared Redis/distributed limiter is required.
- **Quota budgets and burst sizes are unspecified:** Confirm target RPS, burst allowance, and whether limits are per-IP, per-API-key, or per-tenant before hardcoding numbers.

## Verification Checklist

- [ ] Middleware is composed via `ServiceBuilder` with tracing outermost and `HandleErrorLayer` wrapping fallible layers
- [ ] `LoadShedLayer` sits immediately outside `ConcurrencyLimitLayer` and returns `503` on saturation
- [ ] `TimeoutLayer` enforces a bounded handler deadline and returns `408`/`504`
- [ ] Client IP extraction never trusts raw `X-Forwarded-For` from untrusted peers
- [ ] Rate-limited responses return `429 Too Many Requests` with a `Retry-After` header
- [ ] Keyed rate-limiter state is periodically pruned (`retain_recent()` + `shrink_to_fit()`) or bounded by an LRU/TTL cap
