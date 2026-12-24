---
name: rust-http-client-resilience
description: Build resilient outbound HTTP clients in Rust with reqwest. Use when configuring reqwest::Client connection pools, explicit connect and total request timeouts, bounded retries with exponential backoff and jitter on idempotent requests, capped streaming response reads to prevent OOM, TLS and redirect hygiene, or structured upstream error handling.
---

# Rust HTTP Client Resilience

Configure `reqwest::Client` for production workloads where upstream APIs stall, fail intermittently, return oversized payloads, or redirect unexpectedly.

**Core principle:** `reqwest::Client::new()` has **no timeout** and **no response size cap**. Every outbound HTTP client must be pooled, bounded in time, bounded in memory, and strict about which requests may be retried.

## When to Use (and When Not To)

- **Use this skill** when creating or auditing outbound HTTP calls with `reqwest`, adding retry/backoff policies, enforcing response size caps, hardening TLS/redirect policies, or mapping upstream HTTP failures.
- **Do not use this skill** for:
  - Inbound Axum server routing or Tower middleware (use an Axum service design skill).
  - JSON schema design or custom `serde` deserialization (use a Serde patterns skill).

## Imperative Rules

1. **Construct one `reqwest::Client` per logical client and reuse it via clone.** `reqwest::Client` wraps an `Arc` connection pool; calling `Client::new()` or `reqwest::get()` per request disables keep-alive pooling, exhausts ephemeral ports, and repeats TLS handshakes.
2. **Always set explicit `connect_timeout` and total `timeout` (and `read_timeout` for streams).** Never rely on `reqwest` defaults (infinite timeout).
3. **Retry ONLY idempotent requests, with bounded attempts, exponential backoff, and jitter.** Never blindly retry `POST` or `PATCH` without an explicit `Idempotency-Key` contract supported by the server.
4. **Cap response body sizes before buffering.** Check `content_length()` early, then read via `response.chunk().await` with a hard byte ceiling instead of unbounded `.bytes()`, `.text()`, or `.json()`.
5. **Lock down TLS and redirects.** Never set `danger_accept_invalid_certs(true)` in production. Use `https_only(true)` for external HTTPS APIs, and restrict redirects (`Policy::none()` or `Policy::limited(n)`) so auth headers cannot leak across hosts and SSRF redirects are blocked.
6. **Map upstream status codes explicitly.** Treat `error_for_status()` carefully: capture status and a bounded snippet of the error body into a typed `UpstreamError` so callers can distinguish retryable `429`/`503` from permanent `400`/`404`.

## Concrete Before / After Patterns

### 1. Pooled client with explicit timeouts, TLS, and redirect policy

**Before** — per-request client, infinite timeout, default 10-hop redirects:

```rust
pub async fn fetch_profile(url: &str) -> Result<Profile, reqwest::Error> {
    // New pool + TLS config every call; hangs forever if upstream stalls!
    let res = reqwest::get(url).await?;
    res.json::<Profile>().await
}
```

**After** — shared `reqwest::Client` built once at startup with explicit budgets:

```rust
use std::time::Duration;
use reqwest::{redirect, Client};

#[derive(Clone)]
pub struct ProfileClient {
    http: Client,
    base_url: reqwest::Url,
}

impl ProfileClient {
    pub fn new(base_url: reqwest::Url) -> Result<Self, reqwest::Error> {
        let http = Client::builder()
            .connect_timeout(Duration::from_secs(3))
            .read_timeout(Duration::from_secs(10))
            .timeout(Duration::from_secs(15))
            .pool_max_idle_per_host(16)
            .pool_idle_timeout(Duration::from_secs(90))
            .redirect(redirect::Policy::none())
            .https_only(true)
            .user_agent("my-service/1.0")
            .build()?;

        Ok(Self { http, base_url })
    }
}
```

### 2. Bounded retries with full jitter on idempotent requests only

**Before** — retrying every error on every method (including non-idempotent `POST`) with fixed sleep:

```rust
// BAD: duplicates charges/orders on POST timeouts and causes thundering herds.
for _ in 0..5 {
    if let Ok(resp) = client.post(url).json(&charge).send().await {
        return Ok(resp);
    }
    tokio::time::sleep(Duration::from_secs(1)).await;
}
```

**After** — retry only idempotent requests on transient transport errors or `429`/`502`/`503`/`504`, with capped exponential backoff + jitter:

```rust
use std::time::Duration;
use rand::Rng;
use reqwest::{RequestBuilder, Response, StatusCode};

pub fn is_retryable_status(status: StatusCode) -> bool {
    matches!(
        status,
        StatusCode::TOO_MANY_REQUESTS
            | StatusCode::BAD_GATEWAY
            | StatusCode::SERVICE_UNAVAILABLE
            | StatusCode::GATEWAY_TIMEOUT
    )
}

pub fn is_retryable_error(err: &reqwest::Error) -> bool {
    err.is_timeout() || err.is_connect() || err.is_request()
}

/// Only pass idempotent requests (GET/HEAD/PUT/DELETE, or POST with Idempotency-Key).
pub async fn send_idempotent_with_retry(
    build_req: impl Fn() -> RequestBuilder,
    max_attempts: u32,
) -> Result<Response, reqwest::Error> {
    let base_ms: u64 = 100;
    let cap_ms: u64 = 2_000;

    for attempt in 0..max_attempts {
        match build_req().send().await {
            Ok(resp) if !is_retryable_status(resp.status()) || attempt + 1 == max_attempts => {
                return Ok(resp);
            }
            Err(err) if !is_retryable_error(&err) || attempt + 1 == max_attempts => {
                return Err(err);
            }
            _ => {}
        }

        let exp = base_ms.saturating_mul(1u64 << attempt.min(10)).min(cap_ms);
        let jitter_ms = rand::rng().random_range(0..=exp);
        tokio::time::sleep(Duration::from_millis(jitter_ms)).await;
    }

    unreachable!("max_attempts must be >= 1")
}
```

### 3. Capped response body reading to prevent OOM

**Before** — unbounded `.bytes().await` allows a malicious or misconfigured upstream to exhaust RAM:

```rust
let body = response.bytes().await?; // OOM if upstream streams gigabytes
```

**After** — reject oversized `Content-Length` early and enforce a hard byte ceiling while streaming:

```rust
use reqwest::Response;

#[derive(Debug, thiserror::Error)]
pub enum ReadBodyError {
    #[error("upstream response exceeded {limit} bytes")]
    TooLarge { limit: usize },
    #[error(transparent)]
    Transport(#[from] reqwest::Error),
}

pub async fn read_body_capped(
    mut response: Response,
    max_bytes: usize,
) -> Result<Vec<u8>, ReadBodyError> {
    if let Some(len) = response.content_length() {
        if len > max_bytes as u64 {
            return Err(ReadBodyError::TooLarge { limit: max_bytes });
        }
    }

    let initial = response
        .content_length()
        .map(|n| (n as usize).min(max_bytes))
        .unwrap_or(0);
    let mut buf = Vec::with_capacity(initial);

    while let Some(chunk) = response.chunk().await? {
        if buf.len().saturating_add(chunk.len()) > max_bytes {
            return Err(ReadBodyError::TooLarge { limit: max_bytes });
        }
        buf.extend_from_slice(&chunk);
    }

    Ok(buf)
}
```

Details on retry classification, `Retry-After`, and timeout budgets: [references/retry-and-timeout-matrix.md](references/retry-and-timeout-matrix.md).
Details on streaming limits, redirect/SSRF hygiene, and TLS/pool tuning: [references/streaming-and-tls-hygiene.md](references/streaming-and-tls-hygiene.md).

## Common Anti-Patterns

- **Using `reqwest::get(url)` or `Client::new()` inside a handler or loop.** Defeats connection pooling and has no timeouts.
- **Retrying `400`, `401`, `403`, `404`, or `422`.** Permanent client errors will never succeed on retry and amplify load.
- **Retrying `POST` on read timeout without an idempotency key.** The server may have already committed the mutation before the response timed out.
- **Synchronized retries without jitter.** Turns a brief upstream blip into a thundering herd.
- **Setting `danger_accept_invalid_certs(true)` outside an explicit local-only test flag.** Disables TLS server authentication completely.
- **Passing raw `reqwest::Error` directly into HTTP responses.** Leaks upstream internal URLs, DNS names, and query parameters (including API keys in query strings).

## Stop Rules

Stop and ask the user before proceeding when:

- **Mutation retry semantics are unclear:** the caller wants retries on a `POST`/`PATCH` endpoint, and it is unknown whether the upstream API supports `Idempotency-Key` headers.
- **Caller supplies arbitrary URLs (SSRF surface):** fetching user-provided URLs requires DNS-pinning / private-IP blocking (`169.254.169.254`, `10.0.0.0/8`, loopback) beyond basic `Policy::none()`; confirm the threat model before implementing.
- **Upstream SLA / timeout budget is undefined:** total retry time can exceed the inbound server timeout unless total request + retry budgets are coordinated.

## Verification Checklist

- [ ] One `reqwest::Client` built at startup and reused via clone (no per-request `Client::new()` or `reqwest::get()`)
- [ ] Explicit `connect_timeout`, `read_timeout`, and total `timeout` configured
- [ ] Retries restricted to idempotent requests (or `Idempotency-Key`-guarded mutations), with bounded attempts and jittered exponential backoff
- [ ] Only transient errors (`429`, `502`, `503`, `504`, connect/timeout errors) are retried
- [ ] Response bodies read with a hard maximum byte limit before JSON/text parsing
- [ ] TLS verification enabled (`https_only(true)` where applicable) and redirect policy explicitly restricted
- [ ] Upstream errors mapped to a typed domain/client error without leaking secrets or internal URLs
