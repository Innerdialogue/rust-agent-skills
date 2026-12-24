# Retry, Backoff & Timeout Decision Matrix

## 1. Retry Eligibility by HTTP Method

| Method | Safe to Retry Automatically? | Condition |
|---|---|---|
| `GET`, `HEAD`, `OPTIONS` | Yes | Read-only and idempotent by HTTP spec |
| `PUT`, `DELETE` | Usually yes | Verify the specific upstream endpoint is truly idempotent |
| `POST`, `PATCH` | **No** (default) | Only retry if the upstream API documents an `Idempotency-Key` header and the same key is sent on every attempt |

## 2. Retry Eligibility by Status Code / Error

| Outcome | Retry? | Notes |
|---|---|---|
| `429 Too Many Requests` | Yes | Honour `Retry-After` header (clamped to a sane ceiling, e.g. 10s) |
| `502`, `503`, `504` | Yes | Transient gateway/upstream overload |
| `408 Request Timeout` | Caution | Only on idempotent requests |
| `500 Internal Server Error` | Usually no | Often deterministic bugs; retry at most once on pure reads if upstream is known flaky |
| `400`, `401`, `403`, `404`, `409`, `422` | **No** | Permanent failure; retrying wastes quota and latency |
| `err.is_connect()` / `err.is_timeout()` | Yes (idempotent only) | Watch total deadline budget so retries do not outlive the inbound request |
| `err.is_decode()` / `err.is_builder()` | **No** | Local parsing or request construction bug |

## 3. Respecting `Retry-After` Safely

Parse `Retry-After` as delta-seconds (clamped to your max backoff) and fall back to jittered exponential backoff if absent or unparseable:

```rust
use std::time::Duration;
use reqwest::header::RETRY_AFTER;

pub fn parse_retry_after(headers: &reqwest::header::HeaderMap, max_wait: Duration) -> Option<Duration> {
    let val = headers.get(RETRY_AFTER)?.to_str().ok()?.trim();
    let secs: u64 = val.parse().ok()?;
    Some(Duration::from_secs(secs).min(max_wait))
}
```

## 4. Timeout Budget Alignment

Keep your timeout layers nested cleanly so an outbound retry loop never outlives the caller:

```text
Inbound HTTP request timeout (e.g. 15s)
  └── Total upstream operation deadline (e.g. 10s)
        ├── Attempt 1: connect_timeout 2s, total timeout 4s
        ├── Jittered backoff (<= 500ms)
        └── Attempt 2: connect_timeout 2s, total timeout 4s
```

- Always enforce an **overall deadline** (`tokio::time::timeout`) around a retry loop, not just a per-attempt timeout.
- With `reqwest::ClientBuilder`, `timeout()` covers the entire request from connect through reading the full response body; `read_timeout()` covers idle gaps between bytes on streaming responses.
