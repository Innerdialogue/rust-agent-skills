# Axum Extractor & Tower Layer Ordering Reference

## 1. Extractor Ordering (`FromRequestParts` vs `FromRequest`)

Axum splits extractors into two traits:

| Trait | Consumes Body? | Allowed Position | Examples |
|---|---|---|---|
| `FromRequestParts<S>` | No | Anywhere before the final body extractor | `State<T>`, `Path<T>`, `Query<T>`, `HeaderMap`, `TypedHeader<T>`, `Method`, `Uri`, custom auth extractors |
| `FromRequest<S>` | Yes | **Last parameter only** (at most one per handler) | `Json<T>`, `Form<T>`, `String`, `Bytes`, `Body`, `Multipart`, `Request` |

### Custom Extractor Rule of Thumb

- Implement `FromRequestParts<S>` whenever you only need headers, cookies, path, query, or state (e.g., `AuthenticatedUser`, `RequestId`). That way it composes freely with `Json<T>`.
- Only implement `FromRequest<S>` when you need to parse or validate the request body (e.g., `ValidatedJson<T>`).

### `FromRef` Sub-State Slicing

```rust
use std::sync::Arc;
use axum::extract::FromRef;

#[derive(Clone)]
pub struct AppState {
    pub db: sqlx::PgPool,
    pub jwt_keys: Arc<JwtKeys>,
}

impl FromRef<AppState> for sqlx::PgPool {
    fn from_ref(state: &AppState) -> Self {
        state.db.clone() // PgPool is cheaply Arc-cloned internally
    }
}

impl FromRef<AppState> for Arc<JwtKeys> {
    fn from_ref(state: &AppState) -> Self {
        Arc::clone(&state.jwt_keys)
    }
}
```

Or derive it automatically with `#[derive(Clone, axum::extract::FromRef)]` when every field type is distinct.

---

## 2. Tower Layer Execution Order

### Chained `.layer()` (inside-out — easy to misread)

```text
Router
  .layer(A)   <-- wraps Router directly (innermost: runs 3rd on request, 1st on response)
  .layer(B)   <-- wraps A               (middle:    runs 2nd on request, 2nd on response)
  .layer(C)   <-- wraps B               (outermost: runs 1st on request, 3rd on response)
```

### `tower::ServiceBuilder` (outside-in — recommended)

```text
ServiceBuilder::new()
  .layer(C)   <-- outermost: runs 1st on request, 3rd on response
  .layer(B)   <-- middle:    runs 2nd on request, 2nd on response
  .layer(A)   <-- innermost: runs 3rd on request, 1st on response
```

### Recommended Production Layer Stack (top = outermost)

1. **Request ID propagation** (`SetRequestIdLayer` + `PropagateRequestIdLayer`) so every downstream log and error carries the correlation ID.
2. **HTTP Tracing** (`TraceLayer::new_for_http()`) so outer timeouts, panics, and 4xx/5xx responses are all logged.
3. **Panic catching** (`CatchPanicLayer`) so a handler panic becomes a 500 instead of killing the worker connection.
4. **Concurrency / Load shedding / Rate limiting** so overloaded requests fail fast before allocating request bodies.
5. **Timeout** (`TimeoutLayer`) so hung handlers cannot hold sockets indefinitely.
6. **CORS / Compression** (`CorsLayer`, `CompressionLayer`) close to the HTTP boundary.
7. **Body size limit** (`DefaultBodyLimit::max(...)`) before JSON/multipart deserialization.
8. **Route-scoped Auth / RBAC** via `route_layer` on protected sub-routers (runs only on matched routes, never on 404s).

### `.layer()` vs `.route_layer()`

- `.layer()`: runs on **all** requests, including unmatched routes (404) and method-not-allowed (405). Use for tracing, request IDs, CORS, and timeouts.
- `.route_layer()`: runs **only** on matched routes. Use for auth middleware so 404s don't trigger spurious auth failures and route params are available.
