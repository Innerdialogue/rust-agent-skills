# Cardinality, Sampling, and Hot-Loop Guide

## Cardinality Decision Table

| Attribute | Safe on Trace Span? | Safe on Metric Label? | Notes |
|---|---|---|---|
| `http.request.method` (`GET`, `POST`) | Yes | Yes | ~10 values max |
| `http.route` (`/users/{id}`) | Yes | Yes | Bounded by route count; never raw path |
| `http.response.status_code` / status class | Yes | Yes | Bounded (~40 codes or 5 classes) |
| `rpc.service` / `rpc.method` | Yes | Yes | Bounded by proto schema |
| `error.type` (enum variant name) | Yes | Yes | Bounded enum, never raw error string |
| `user.id` / `tenant.id` (high count) | Yes (if non-PII) | **No** | Explodes time series |
| `request.id` / `trace.id` / UUID | Yes | **No** | 1 series per request -> OOM |
| Raw URL / query string / SQL text | Redacted only | **No** | Unbounded + PII risk |

## Sampling Strategy

- **Local dev / staging:** `Sampler::AlwaysOn` (ratio `1.0`) so every test request is visible.
- **Production default:** `Sampler::ParentBased(Box::new(Sampler::TraceIdRatioBased(0.05)))` (5%–10%, tuned to traffic volume).
- **Never use bare `TraceIdRatioBased` without `ParentBased`** in microservices: each hop would roll the dice independently and produce broken, half-missing traces.
- **Error & slow-request retention:** Keep head sampling simple in the app and let the OpenTelemetry Collector perform tail-based sampling for `status == ERROR` or `latency > threshold` when full error capture is required.

## Hot-Loop Performance Checklist

- Avoid `tracing::span!` inside inner loops processing thousands of items per second.
- Avoid eager `format!` in disabled log/span levels; pass fields directly (`id = %id`) so formatting only runs when a subscriber accepts the event/span.
- Prefer `opentelemetry_sdk::trace::BatchConfigBuilder` tuned to your burst size (default max queue size is 2048; if spans drop under load, raise queue size or lower sampling ratio rather than switching to synchronous export).
- Never block request threads on OTLP exporter failure — OTLP batch export runs asynchronously and drops spans when the queue is full rather than stalling traffic.
