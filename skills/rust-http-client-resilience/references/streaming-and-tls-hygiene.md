# Streaming Size Limits, Redirects & TLS Hygiene

## 1. Preventing OOM on Upstream Responses

Calling `response.json::<T>().await`, `response.text().await`, or `response.bytes().await` buffers the entire response body into memory with **no upper bound**.

- Pick an explicit byte ceiling per integration (e.g., `1 MiB` for JSON APIs, `10 MiB` for document downloads).
- Check `response.content_length()` first to reject obviously oversized responses before reading a single byte.
- Always enforce the limit inside the `response.chunk().await` loop too, because `Transfer-Encoding: chunked` responses omit `Content-Length` and malicious servers can lie about it.
- Even when reading error bodies (`status >= 400`) for logging, cap the snippet (e.g., `4 KiB`) and never log sensitive tokens or PII.

## 2. Redirect Hygiene

By default, `reqwest` follows up to 10 redirects.

- For service-to-service APIs, prefer `redirect::Policy::none()`. Unexpected `301`/`302` responses on API calls usually indicate misconfiguration, captive portals, or an auth login redirect.
- If redirects must be followed, use `redirect::Policy::limited(3)` or `redirect::Policy::custom(...)` that validates scheme (`https`) and allowed hosts.
- Note that `reqwest` strips `Authorization` on cross-origin redirects by default, but custom auth headers (e.g., `X-Api-Key`) are **not** automatically stripped unless you handle redirects explicitly.

## 3. TLS & `Cargo.toml` Feature Hygiene

Prefer `rustls` (`rustls-tls`) for reproducible, static-friendly TLS builds without OpenSSL system library drift:

```toml
[dependencies]
reqwest = { version = "0.12", default-features = false, features = ["rustls-tls", "json", "gzip"] }
```

- Disable `default-features` when selecting `rustls-tls` so `native-tls` / OpenSSL is not pulled in accidentally.
- Never ship `danger_accept_invalid_certs(true)` or `danger_accept_invalid_hostnames(true)`.
- Use `https_only(true)` for all external third-party API clients.

## 4. Connection Pool Tuning

- Set `pool_max_idle_per_host` based on expected concurrency per upstream host (e.g., `16`–`64`).
- Set `pool_idle_timeout` (e.g., `60s`–`90s`) slightly shorter than the upstream load balancer's idle keep-alive timeout to reduce stale-connection reset errors.
- Enable `tcp_keepalive(Duration::from_secs(30))` on long-lived connections behind NATs or cloud load balancers.
