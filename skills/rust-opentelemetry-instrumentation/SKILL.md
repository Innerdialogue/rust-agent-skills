---
name: rust-opentelemetry-instrumentation
description: Wire OpenTelemetry distributed tracing and metrics in Rust with tracing-opentelemetry, opentelemetry_sdk, and OTLP exporters, propagating W3C traceparent context across HTTP and async boundaries, enforcing low-cardinality span names and metric labels, configuring sampling, and ensuring clean shutdown flush. Use when adding or auditing OpenTelemetry instrumentation in Rust services.
---

# Rust OpenTelemetry Instrumentation

## Overview

OpenTelemetry lets `tracing` spans and application metrics flow across service boundaries into any OTLP-compatible backend. Misconfigured telemetry, however, silently drops spans on exit, breaks trace stitching across HTTP calls, explodes metric cardinality bills, or burns CPU in hot loops.

**Core principle:** wire `tracing-opentelemetry` onto a `tracing_subscriber` registry, propagate W3C `traceparent` on every inbound/outbound hop, keep span names and metric attributes strictly low-cardinality, sample intentionally, and flush/shut down providers before process exit.

## When to Use

- Adding OTLP trace or metric export to a Rust service (`axum`, `tonic`, `reqwest`, background workers).
- Fixing disconnected traces across services or spawned Tokio tasks.
- Auditing OpenTelemetry setup for high-cardinality metric explosions, dropped spans on shutdown, or hot-loop overhead.

**When NOT to use:**
- Local structured logging setup without OTLP/distributed tracing (use `rust-structured-logging-and-tracing`).

## Core Rules

1. **Install W3C `TraceContextPropagator` globally at startup.** Without `global::set_text_map_propagator(TraceContextPropagator::new())`, `inject_context` and `extract` are no-ops and every service starts an orphan trace.
2. **Use route templates for span names, never raw URLs.** Name HTTP spans `GET /users/{id}` using `axum::extract::MatchedPath`, never `GET /users/94812`. Raw paths destroy trace aggregation and alert grouping.
3. **Keep metric attributes strictly bounded.** Allowed labels: HTTP method, route template, status class (`2xx`/`4xx`/`5xx`), error kind, region. Forbidden labels: `user_id`, `request_id`, UUIDs, emails, raw URLs, query strings, timestamps. Put high-cardinality identifiers on *span* attributes/events, never on *metric* labels.
4. **Propagate context across both HTTP and async task boundaries.** Extract `traceparent` on inbound requests, inject it on outbound `reqwest`/gRPC calls, and propagate `Span::current()` into `tokio::spawn` with `.instrument(Span::current())`.
5. **Use parent-based ratio sampling in production.** Configure `Sampler::ParentBased(Box::new(Sampler::TraceIdRatioBased(ratio)))` so downstream services honor upstream sampling decisions rather than fragmenting traces.
6. **Never create spans or allocate attributes inside hot loops.** Instrument the enclosing batch/operation once and record aggregate counts (`items_processed`, `bytes_read`) on the parent span.
7. **Always flush and shut down providers on exit.** Call `tracer_provider.shutdown()` (and `meter_provider.shutdown()`) during graceful shutdown so batched OTLP spans are not dropped when the runtime exits.

## Before / After Patterns

### 1. Low-Cardinality Span Naming and Metric Labels

```rust
// BEFORE: raw path explodes span/metric cardinality; user_id on a counter OOMs Prometheus/OTLP.
let span = tracing::info_span!("http_request", otel.name = %req.uri().path());
requests_counter.add(1, &[
    KeyValue::new("path", req.uri().path().to_owned()),
    KeyValue::new("user_id", user_id.to_string()), // HIGH CARDINALITY BUG
]);
```

```rust
// AFTER: route template for span name & metric label; user_id stays on span attributes only.
use axum::extract::MatchedPath;
use opentelemetry::KeyValue;

let route = req
    .extensions()
    .get::<MatchedPath>()
    .map(|p| p.as_str())
    .unwrap_or("unmatched");
let method = req.method().as_str();

let span = tracing::info_span!(
    "http.server.request",
    otel.name = %format!("{method} {route}"),
    http.request.method = %method,
    http.route = %route,
    user.id = %user_id, // safe on traces, never on metrics
);

requests_counter.add(1, &[
    KeyValue::new("http.request.method", method.to_owned()),
    KeyValue::new("http.route", route.to_owned()),
    KeyValue::new("http.response.status_code", status.as_u16() as i64),
]);
```

### 2. Propagating W3C `traceparent` on Outbound `reqwest` Calls

```rust
// BEFORE: outbound HTTP call sends no traceparent; downstream starts a disconnected root trace.
let resp = client.get(url).send().await?;
```

```rust
// AFTER: inject the active OpenTelemetry context into outgoing HTTP headers.
use opentelemetry::{global, propagation::Injector};
use reqwest::header::{HeaderMap, HeaderName, HeaderValue};
use tracing_opentelemetry::OpenTelemetrySpanExt;

struct HeaderInjector<'a>(&'a mut HeaderMap);

impl Injector for HeaderInjector<'_> {
    fn set(&mut self, key: &str, value: String) {
        if let (Ok(name), Ok(val)) = (
            HeaderName::from_bytes(key.as_bytes()),
            HeaderValue::from_str(&value),
        ) {
            self.0.insert(name, val);
        }
    }
}

pub fn inject_trace_headers(headers: &mut HeaderMap) {
    let cx = tracing::Span::current().context();
    global::get_text_map_propagator(|prop| {
        prop.inject_context(&cx, &mut HeaderInjector(headers));
    });
}
```

### 3. Avoiding Hot-Loop Telemetry Overhead

```rust
// BEFORE: 100,000 child spans per batch -> massive CPU, heap, and OTLP export overhead.
for record in &batch {
    let _span = tracing::debug_span!("parse_record", id = record.id).entered();
    process(record)?;
}
```

```rust
// AFTER: one span for the batch; record aggregate summary fields once at the end.
let span = tracing::info_span!(
    "batch.process",
    batch.size = batch.len() as u64,
    batch.errors = tracing::field::Empty,
);
let _guard = span.enter(); // sync loop only (no .await inside)
let mut errors = 0u64;
for record in &batch {
    if process(record).is_err() {
        errors += 1;
    }
}
span.record("batch.errors", errors);
```

Complete OTLP provider wiring, inbound Tower/`axum` context extraction, and graceful shutdown sequence: [references/otlp-setup-and-propagation.md](references/otlp-setup-and-propagation.md).

Cardinality budgets, sampling strategies, and hot-loop overhead checklist: [references/cardinality-and-sampling-guide.md](references/cardinality-and-sampling-guide.md).

## Common Anti-Patterns

| Anti-Pattern | Failure Mode | Fix |
|---|---|---|
| Omitting `global::set_text_map_propagator` | `traceparent` never read or written; broken distributed traces | Register `TraceContextPropagator::new()` once during startup |
| Putting `user_id` / UUID / raw URL in metric labels | Unbounded time-series explosion (OOM / billing spike) | Restrict metric labels to bounded enums and route templates |
| Using `SimpleSpanProcessor` in production | Blocks request threads on synchronous network export per span | Use `with_batch_exporter(...)` with Tokio runtime |
| Exiting `main()` without calling `provider.shutdown()` | Final batch of spans and shutdown errors silently dropped | Call `tracer_provider.shutdown()` after HTTP server drains |
| `Sampler::AlwaysOn` at high RPS | Saturates collector bandwidth and storage budget | Use `ParentBased(TraceIdRatioBased(ratio))` driven by env config |
| Creating spans inside tight loops or per-byte parsers | Latency regression and OTLP queue overflow | Instrument the outer operation and record aggregate counters |

## Stop Rules

Stop and ask the user before proceeding if:
- **OpenTelemetry crate versions are pinned in `Cargo.toml`:** `opentelemetry`, `opentelemetry_sdk`, `opentelemetry-otlp`, and `tracing-opentelemetry` require tightly matched minor versions; inspect `Cargo.lock`/`Cargo.toml` first and confirm before upgrading.
- **Collector protocol or auth is unspecified:** Confirm whether the target collector expects OTLP/gRPC (`4317`) or OTLP/HTTP (`4318`), TLS, or vendor auth headers.
- **Sampling rate and SLO requirements are unknown:** Confirm the production sampling ratio and whether error/slow traces are tail-sampled at the collector.

## Verification Checklist

- [ ] `TraceContextPropagator` is installed globally before handling traffic
- [ ] Inbound HTTP/gRPC middleware extracts `traceparent` and sets `span.set_parent(parent_cx)`
- [ ] Outbound HTTP/gRPC clients inject `traceparent` from `Span::current().context()`
- [ ] Spawned async tasks carry `.instrument(Span::current())`
- [ ] Every HTTP span name uses the route template (`MatchedPath`), never raw paths
- [ ] Zero unbounded identifiers appear in metric attributes
- [ ] `tracer_provider.shutdown()` (and `meter_provider.shutdown()`) runs on graceful shutdown
