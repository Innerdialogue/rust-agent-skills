# Rate-Limiter Keys, Trusted Proxies, and Memory Hygiene

## Safe Client IP Extraction Behind Reverse Proxies

Never do `headers.get("x-forwarded-for").split(',').next()` — an attacker can prepend any fake IP:

```text
Attacker sends:   X-Forwarded-For: 203.0.113.99
ALB appends peer: X-Forwarded-For: 203.0.113.99, 198.51.100.7
                                    ▲ spoofed     ▲ real client IP
```

**Correct algorithm:**
1. Obtain the TCP peer address via `axum::extract::ConnectInfo<SocketAddr>` (requires `app.into_make_service_with_connect_info::<SocketAddr>()`).
2. If `peer_ip` is **not** in your configured `trusted_proxies` list, ignore `X-Forwarded-For` completely and return `peer_ip`.
3. If `peer_ip` **is** a trusted proxy, parse `X-Forwarded-For` from **right to left**, skipping any IPs that are also in `trusted_proxies`. The first non-trusted IP encountered is the real client IP.

```rust
use std::net::IpAddr;

pub fn extract_client_ip(
    peer: IpAddr,
    xff_header: Option<&str>,
    is_trusted_proxy: impl Fn(IpAddr) -> bool,
) -> IpAddr {
    if !is_trusted_proxy(peer) {
        return peer;
    }
    let Some(xff) = xff_header else { return peer };
    for part in xff.rsplit(',') {
        if let Ok(ip) = part.trim().parse::<IpAddr>() {
            if !is_trusted_proxy(ip) {
                return ip;
            }
        }
    }
    peer
}
```

## Returning `429 Too Many Requests` with `Retry-After`

```rust
use axum::{http::{HeaderValue, StatusCode, header::RETRY_AFTER}, response::{IntoResponse, Response}};
use governor::clock::{Clock, DefaultClock};

pub fn check_rate_limit(limiter: &KeyedLimiter, key: IpAddr) -> Result<(), Response> {
    match limiter.check_key(&key) {
        Ok(()) => Ok(()),
        Err(not_until) => {
            let wait_secs = not_until
                .wait_time_from(DefaultClock::default().now())
                .as_secs()
                .max(1);
            let mut resp = (StatusCode::TOO_MANY_REQUESTS, "rate limit exceeded").into_response();
            if let Ok(val) = HeaderValue::from_str(&wait_secs.to_string()) {
                resp.headers_mut().insert(RETRY_AFTER, val);
            }
            Err(resp)
        }
    }
}
```

## Preventing Memory Leaks in Per-Key Limiters

- **Always prune keyed `governor` limiters:** Call `limiter.retain_recent(); limiter.shrink_to_fit();` every 30–60 seconds from a background task holding a `Weak<RateLimiter>` so the task exits cleanly when the limiter is dropped.
- **Normalize IPv6 addresses to `/64` prefixes:** A single attacker on an IPv6 `/64` allocation controls `2^64` distinct addresses; keying on raw IPv6 `/128` bypasses rate limits AND explodes map memory. Mask IPv6 addresses to their `/64` network prefix before keying.
- **In-memory vs distributed:** In-memory `governor` adds ~sub-microsecond overhead and has zero external failure modes. Divide global quotas by replica count (or add a small headroom factor) unless strict cross-pod accounting is a hard requirement, in which case use a Redis-backed token bucket with a fail-open/fail-closed policy explicitly chosen for Redis outages.
