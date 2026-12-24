---
name: rust-structured-logging-and-tracing
description: "Instrument Rust services with tracing and tracing-subscriber using structured key-value fields, #[instrument(skip_all, fields(...))] to prevent leaking secrets/PII/large payloads, safe EnvFilter defaults, production JSON vs local dev formatting, and async span hygiene with .instrument(span). Use when adding logging, configuring subscribers, or auditing tracing in Rust applications."
---

# Rust Structured Logging and Tracing

## Overview

Unstructured `info!("user {} failed: {}", id, err)` logs break log aggregation, invite accidental secret leaks, and lose async task context. `tracing` models execution as structured events inside hierarchical **spans** with typed key-value fields.

**Core principle:** emit structured fields (not `format!` strings), default to `skip_all` on `#[instrument]` so secrets and payloads never leak by accident, initialize the subscriber once in `main`, and attach spans to futures with `.instrument(span)` instead of holding guards across `.await`.

## When to Use

- Setting up `tracing` + `tracing-subscriber` in a Rust binary or web service.
- Instrumenting handlers, DB calls, or background jobs with spans and structured fields.
- Auditing existing logs for PII/secret leaks, missing async context, or `EnteredGuard`-across-`.await` bugs.

**When NOT to use:**
- Exporting distributed traces or metrics to OTLP/Jaeger/Prometheus (use `rust-opentelemetry-instrumentation`).

## Core Rules

1. **Libraries emit; binaries subscribe.** Library crates depend only on `tracing` and emit spans/events. Only the binary's `main()` initializes `tracing_subscriber`.
2. **Use structured fields, not string interpolation.** Pass `user_id = %id, latency_ms = elapsed_ms` as fields and keep the event message a static, low-cardinality string (`"order created"`) so log backends can index and alert on fields.
3. **Default to `skip_all` on `#[instrument]`.** Prefer `#[instrument(skip_all, fields(order_id = %cmd.id))]` over bare `#[instrument]`. Bare `#[instrument]` logs every argument's `Debug` output — leaking passwords, JWTs, PII, or megabyte request bodies whenever a new parameter is added.
4. **Configure `EnvFilter` with a safe fallback.** Use `EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new("info,my_service=debug"))`. Never `.unwrap()` `RUST_LOG` and never default to `trace` in production.
5. **Emit JSON in production, compact/pretty in local dev.** Switch the `fmt::Layer` format via an explicit config flag (`LOG_FORMAT=json|pretty`), using `.json().flatten_event(true)` in production so fields sit at the top level.
6. **Never hold `span.enter()` (`EnteredGuard`) across `.await`.** In async code, attach spans with `tracing::Instrument::instrument(fut, span)` (or `#[instrument]`, which does this automatically). Holding an `EnteredGuard` across `.await` corrupts span nesting across tasks and breaks `Send`.

## Before / After Patterns

### 1. Secret-Safe `#[instrument]` and Structured Fields

```rust
// BEFORE: bare #[instrument] dumps password & headers via Debug; format! destroys structure.
#[tracing::instrument]
pub async fn login(email: String, password: String, auth_header: String) -> Result<Session, AuthError> {
    let start = std::time::Instant::now();
    let session = verify(&email, &password).await?;
    tracing::info!("Login succeeded for {} in {}ms", email, start.elapsed().as_millis());
    Ok(session)
}
```

```rust
// AFTER: skip_all opts in only safe fields; static message + typed key-value fields.
#[tracing::instrument(
    name = "auth.login",
    skip_all,
    fields(user_id = tracing::field::Empty, outcome = tracing::field::Empty),
)]
pub async fn login(email: &Email, password: &SecretString) -> Result<Session, AuthError> {
    let start = std::time::Instant::now();
    let session = verify(email, password).await?;

    let span = tracing::Span::current();
    span.record("user_id", tracing::field::display(&session.user_id));
    span.record("outcome", "ok");

    tracing::info!(
        user_id = %session.user_id,
        latency_ms = start.elapsed().as_millis() as u64,
        "user login succeeded"
    );
    Ok(session)
}
```

### 2. Async Span Hygiene (`.instrument` vs `enter()`)

```rust
// BEFORE: EnteredGuard held across .await — non-Send and bleeds span into other tasks on this thread.
async fn process_job(job_id: u64) {
    let span = tracing::info_span!("process_job", job_id);
    let _guard = span.enter(); // BUG: held across .await!
    fetch_payload(job_id).await;
    save_result(job_id).await;
}
```

```rust
// AFTER: attach the span to the future so it enters/exits on every poll.
use tracing::Instrument;

async fn process_job(job_id: u64) {
    let span = tracing::info_span!("process_job", job_id);
    async move {
        fetch_payload(job_id).await;
        save_result(job_id).await;
    }
    .instrument(span)
    .await;
}

// And when spawning background work, propagate the current span explicitly:
let handle = tokio::spawn(run_worker(job_id).instrument(tracing::Span::current()));
```

### 3. Production JSON vs Local Dev Subscriber Setup

```rust
// Cargo.toml:
// tracing = "0.1"
// tracing-subscriber = { version = "0.3", features = ["env-filter", "json"] }

use tracing_subscriber::{EnvFilter, fmt, layer::SubscriberExt, util::SubscriberInitExt};

pub fn init_tracing(json_logs: bool) {
    let filter = EnvFilter::try_from_default_env()
        .unwrap_or_else(|_| EnvFilter::new("info,my_service=debug,tower_http=info,sqlx=warn"));

    let registry = tracing_subscriber::registry().with(filter);
    if json_logs {
        registry
            .with(fmt::layer().json().flatten_event(true).with_current_span(true))
            .init();
    } else {
        registry.with(fmt::layer().compact()).init();
    }
}
```

Complete subscriber setup (including `tracing-appender` non-blocking guard lifetime and `log` crate bridging): [references/subscriber-and-envfilter-setup.md](references/subscriber-and-envfilter-setup.md).

PII redaction newtypes, field sigils (`%` vs `?`), and async span propagation patterns: [references/pii-redaction-and-async-spans.md](references/pii-redaction-and-async-spans.md).

## Common Anti-Patterns

| Anti-Pattern | Failure Mode | Fix |
|---|---|---|
| Bare `#[instrument]` on handlers/services | Logs secrets, PII, `State`, or huge structs via `Debug` | Use `#[instrument(skip_all, fields(...))]` |
| `info!("user {id} failed: {err}")` | Unsearchable text; breaks dashboards and alerts | `info!(user_id = %id, error = %err, "request failed")` |
| `let _g = span.enter(); foo().await;` | Corrupts concurrent task spans; breaks `Send` futures | Use `foo().instrument(span).await` or `#[instrument]` |
| `EnvFilter::from_default_env()` (panicking) | Invalid `RUST_LOG` crashes process on startup | Use `try_from_default_env().unwrap_or_else(...)` |
| Initializing subscriber inside a library crate | Breaks downstream apps or panics with double-init | Emit `tracing` events only; init in binary `main()` |
| Dropping `tracing_appender::non_blocking` `WorkerGuard` inside `init()` | Buffered logs silently lost on shutdown or panic | Return `WorkerGuard` to `main()` and keep it alive until exit |

## Stop Rules

Stop and ask the user before proceeding if:
- **Log schema conventions already exist:** Check if the team expects specific JSON field names (e.g. `service`, `env`, `trace_id`, `msg` vs `message`) before changing formatter options.
- **PII classification is unclear:** Confirm which domain fields (email, IP address, phone, tenant ID) must be redacted or hashed vs logged in plain text.
- **Existing `log` macro calls dominate:** Confirm whether to bridge `log` via `tracing-log` (enabled by default in `tracing-subscriber`) or migrate call sites to `tracing`.

## Verification Checklist

- [ ] Subscriber is initialized once in `main()`, never in library crates
- [ ] Every `#[instrument]` uses `skip_all` (or explicitly skips secrets, PII, `State`, and large bodies)
- [ ] Events use static messages with typed key-value fields (`%` / `?`) rather than `format!`
- [ ] `EnvFilter` has a safe non-panicking fallback and silences noisy dependencies (`sqlx`, `hyper`, `h2`) appropriately
- [ ] Production emits JSON logs; local dev uses compact/pretty formatting
- [ ] Zero `EnteredGuard` values are held across `.await` points; `tokio::spawn` tasks propagate spans with `.instrument(...)`
