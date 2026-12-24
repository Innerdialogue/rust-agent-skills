---
name: rust-axum-service-design
description: Design and refactor Axum HTTP services with clean router composition, State<Arc<AppState>> and FromRef sub-state slicing, ordered typed extractors, leak-free IntoResponse error types, Tower ServiceBuilder layers, graceful shutdown, and ServiceExt::oneshot handler tests. Use when building, structuring, reviewing, or testing an axum web service or API.
---

# Rust Axum Service Design

Structure `axum` services around thin HTTP handlers, explicit typed state, leak-free error responses, predictable Tower middleware ordering, and fast in-process router tests.

**Core principle:** keep HTTP transport concerns (routing, extractors, status codes, headers) at the handler boundary and push business rules into plain Rust services that take explicit dependencies.

## When to Use (and When Not To)

- **Use this skill** when designing or refactoring an `axum` router, wiring `AppState` / `FromRef`, defining `IntoResponse` errors, stacking `tower` / `tower-http` layers, adding graceful shutdown, or writing handler tests.
- **Do not use this skill** for:
  - Outbound HTTP client retries and timeouts (use an HTTP client resilience skill).
  - SQL query design or migrations (use a SQLx skill).
  - Auth cryptography, JWT verification, or cookie flags (use an auth/session security skill).

## Imperative Rules

1. **Build the router in a pure constructor function** (`pub fn build_router(state: AppState) -> Router`) separate from `main()` TCP binding so integration tests exercise the exact production router and middleware stack via `tower::ServiceExt::oneshot`.
2. **Share state with `Arc` inside `AppState` and slice with `#[derive(FromRef)]`** so handlers request only the narrow dependency they need (e.g., `State<OrderRepo>`) instead of coupling every handler to the full `AppState`.
3. **Order extractors strictly: `FromRequestParts` first, at most one `FromRequest` (body consumer) last.** Putting `Json<T>`, `Bytes`, or `String` before `Path`, `Query`, `State`, or `HeaderMap` fails to compile.
4. **Never return raw `anyhow::Error`, `sqlx::Error`, or `format!("{err:?}")` to HTTP clients.** Map internal errors to a typed `AppError` implementing `IntoResponse` that logs full details server-side and returns a stable, sanitized client payload.
5. **Stack middleware with `tower::ServiceBuilder`** so layers read top-to-bottom (outermost first) instead of reversing mental order with chained `.layer()` calls.
6. **Always wire graceful shutdown** on `axum::serve(...).with_graceful_shutdown(...)` handling `SIGINT` and `SIGTERM` so in-flight requests drain cleanly.
7. **Keep handlers thin.** Parse inputs via extractors, call a domain/service method, and map the `Result` to an HTTP response.

## Concrete Before / After Patterns

### 1. Sub-state slicing with `FromRef` + pure router constructor

**Before** — monolithic state coupled into every handler, router trapped in `main()`:

```rust
struct AppState {
    db: PgPool,
    mailer: Mailer,
    billing: BillingClient,
}

async fn get_order(
    State(state): State<Arc<AppState>>,
    Path(id): Path<Uuid>,
) -> Result<Json<OrderDto>, (StatusCode, String)> {
    // Handler reaches directly into state.db and leaks DB error text.
    let row = sqlx::query_as("SELECT ... WHERE id = $1")
        .bind(id)
        .fetch_one(&state.db)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;
    Ok(Json(row))
}
```

**After** — `FromRef` slices narrow dependencies, `build_router` is testable, and `AppError` hides internals:

```rust
use std::sync::Arc;
use axum::{
    extract::{FromRef, Path, State},
    routing::get,
    Json, Router,
};
use uuid::Uuid;

#[derive(Clone, FromRef)]
pub struct AppState {
    pub orders: Arc<dyn OrderService>,
    pub mailer: Arc<dyn Mailer>,
}

pub fn build_router(state: AppState) -> Router {
    Router::new()
        // axum 0.8+ path syntax uses /{id} (use /:id on axum 0.7)
        .route("/v1/orders/{id}", get(get_order))
        .with_state(state)
}

async fn get_order(
    State(orders): State<Arc<dyn OrderService>>,
    Path(id): Path<Uuid>,
) -> Result<Json<OrderDto>, AppError> {
    let order = orders.find(id).await?;
    Ok(Json(OrderDto::from(order)))
}
```

### 2. Typed `IntoResponse` error that never leaks internals

**Before** — `Result<_, String>` or `anyhow` wrapper returning raw database/library errors:

```rust
async fn create_user(Json(body): Json<CreateUser>) -> Result<StatusCode, (StatusCode, String)> {
    repo.insert(body)
        .await
        .map_err(|e| (StatusCode::INTERNAL_SERVER_ERROR, format!("{e:#}")))?;
    Ok(StatusCode::CREATED)
}
```

**After** — explicit domain error enum mapping to status codes, logging internals with `tracing`:

```rust
use axum::{http::StatusCode, response::{IntoResponse, Response}, Json};
use serde::Serialize;

#[derive(Debug, thiserror::Error)]
pub enum AppError {
    #[error("resource not found")]
    NotFound,
    #[error("validation failed: {0}")]
    Validation(String),
    #[error("conflict: {0}")]
    Conflict(String),
    #[error(transparent)]
    Internal(#[from] anyhow::Error),
}

#[derive(Serialize)]
struct ErrorBody {
    code: &'static str,
    message: String,
}

impl IntoResponse for AppError {
    fn into_response(self) -> Response {
        let (status, code, message) = match self {
            Self::NotFound => (StatusCode::NOT_FOUND, "not_found", "resource not found".into()),
            Self::Validation(msg) => (StatusCode::UNPROCESSABLE_ENTITY, "validation_error", msg),
            Self::Conflict(msg) => (StatusCode::CONFLICT, "conflict", msg),
            Self::Internal(err) => {
                tracing::error!(error = ?err, "unhandled internal error");
                (
                    StatusCode::INTERNAL_SERVER_ERROR,
                    "internal_error",
                    "an internal error occurred".into(),
                )
            }
        };
        (status, Json(ErrorBody { code, message })).into_response()
    }
}
```

### 3. Predictable Tower layer ordering with `ServiceBuilder`

**Before** — chained `.layer()` calls execute bottom-to-top, easily inverting tracing, timeout, and body-limit order:

```rust
let app = router
    .layer(TraceLayer::new_for_http())       // runs LAST on request!
    .layer(TimeoutLayer::new(Duration::from_secs(30)))
    .layer(DefaultBodyLimit::max(1024 * 1024));
```

**After** — `ServiceBuilder` executes top-to-bottom (outermost to innermost):

```rust
use std::time::Duration;
use axum::{extract::DefaultBodyLimit, http::StatusCode};
use tower::ServiceBuilder;
use tower_http::{
    catch_panic::CatchPanicLayer,
    timeout::TimeoutLayer,
    trace::TraceLayer,
};

let middleware = ServiceBuilder::new()
    .layer(TraceLayer::new_for_http())
    .layer(CatchPanicLayer::new())
    .layer(TimeoutLayer::with_status_code(
        StatusCode::REQUEST_TIMEOUT,
        Duration::from_secs(30),
    ))
    .layer(DefaultBodyLimit::max(1024 * 1024));

let app = build_router(state).layer(middleware);
```

### 4. In-process handler testing with `tower::ServiceExt::oneshot`

```rust
#[cfg(test)]
mod tests {
    use super::*;
    use axum::{body::Body, http::{Request, StatusCode}};
    use tower::ServiceExt;

    #[tokio::test]
    async fn missing_order_returns_404_json() {
        let app = build_router(fake_app_state());
        let req = Request::builder()
            .uri(format!("/v1/orders/{}", Uuid::nil()))
            .body(Body::empty())
            .unwrap();

        let res = app.oneshot(req).await.unwrap();
        assert_eq!(res.status(), StatusCode::NOT_FOUND);
    }
}
```

Details on extractor ordering and `ServiceBuilder` semantics: [references/extractor-and-layer-ordering.md](references/extractor-and-layer-ordering.md).
Details on error envelopes, graceful shutdown, and test harnesses: [references/error-and-testing-patterns.md](references/error-and-testing-patterns.md).

## Common Anti-Patterns

- **Putting `Json<T>` before `Path<T>` or `State<S>`.** Body extractors consume the request and must be the final handler parameter.
- **Wrapping `Router` state in `Arc<Mutex<...>>` and holding the lock across `.await`.** Use `tokio::sync` only when async locking is truly required, or prefer lock-free/pooled clients (`PgPool`, `reqwest::Client`).
- **Using `Extension<T>` for core application dependencies.** `Extension` fails at runtime with 500 if forgotten; `State<T>` is checked at compile time.
- **Returning `e.to_string()` on 500 responses.** Leaks SQL schemas, hostnames, and stack details to callers.
- **Binding a real TCP port in unit tests.** Slow, flaky under parallel test runs, and unnecessary when `oneshot` runs the full router and middleware in memory.
- **Forgetting `DefaultBodyLimit` or request timeouts.** Leaves the server exposed to OOM and slowloris exhaustion.

## Stop Rules

Stop and ask the user before proceeding when:

- **Error contract is externally versioned:** changing HTTP status codes or JSON error field names would break existing API clients or OpenAPI specs.
- **Axum major version mismatch:** the crate's `Cargo.toml` pins `axum 0.6` or `0.7` and the change requires path syntax (`/:id` vs `/{id}`) or `axum::serve` migration not requested by the user.
- **Shared mutable state requires cross-instance coordination:** an in-memory `Arc<RwLock<...>>` will silently break under horizontal scaling; confirm whether state belongs in PostgreSQL or Redis.

## Verification Checklist

- [ ] Router constructed in a pure `build_router` function separate from `main()`
- [ ] Handlers take narrow `State<T>` slices via `FromRef` rather than `Extension<T>`
- [ ] Body-consuming extractors (`Json`, `Bytes`, `String`, `Multipart`) are the last parameter
- [ ] `AppError::into_response` logs internal errors server-side and never leaks internal strings to clients
- [ ] Middleware stacked with `ServiceBuilder` in explicit outer-to-inner order (trace -> panic catch -> timeout -> body limit)
- [ ] `axum::serve` wired with `with_graceful_shutdown` handling `SIGINT` and `SIGTERM`
- [ ] Handler integration tests exercise the router via `tower::ServiceExt::oneshot`
