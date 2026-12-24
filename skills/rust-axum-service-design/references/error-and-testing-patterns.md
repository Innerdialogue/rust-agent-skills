# Axum Error Envelopes, Graceful Shutdown & Testing Reference

## 1. Consistent Error Envelope + Request ID

Keep error responses uniform across both handler errors (`AppError`) and extractor rejections (`JsonRejection`, `PathRejection`).

```rust
use axum::{
    extract::{rejection::JsonRejection, FromRequest, Request},
    http::StatusCode,
    response::{IntoResponse, Response},
    Json,
};
use serde::{de::DeserializeOwned, Serialize};

/// Custom JSON extractor that converts Axum's plain-text JsonRejection
/// into your structured AppError envelope.
pub struct ApiJson<T>(pub T);

impl<S, T> FromRequest<S> for ApiJson<T>
where
    T: DeserializeOwned,
    S: Send + Sync,
{
    type Rejection = AppError;

    async fn from_request(req: Request, state: &S) -> Result<Self, Self::Rejection> {
        match Json::<T>::from_request(req, state).await {
            Ok(Json(value)) => Ok(Self(value)),
            Err(rejection) => Err(map_json_rejection(rejection)),
        }
    }
}

fn map_json_rejection(rejection: JsonRejection) -> AppError {
    match rejection {
        JsonRejection::JsonDataError(_) | JsonRejection::JsonSyntaxError(_) => {
            AppError::Validation("malformed JSON payload".into())
        }
        JsonRejection::MissingJsonContentType(_) => {
            AppError::Validation("Content-Type must be application/json".into())
        }
        _ => AppError::Validation("invalid request body".into()),
    }
}
```

---

## 2. Graceful Shutdown Wiring

Handle both `Ctrl+C` (`SIGINT`) and Unix `SIGTERM` (sent by Docker/Kubernetes/systemd):

```rust
use tokio::net::TcpListener;
use tokio::signal;

pub async fn serve(listener: TcpListener, app: axum::Router) -> std::io::Result<()> {
    axum::serve(listener, app)
        .with_graceful_shutdown(shutdown_signal())
        .await
}

async fn shutdown_signal() {
    let ctrl_c = async {
        signal::ctrl_c()
            .await
            .expect("failed to install Ctrl+C handler");
    };

    #[cfg(unix)]
    let terminate = async {
        signal::unix::signal(signal::unix::SignalKind::terminate())
            .expect("failed to install SIGTERM handler")
            .recv()
            .await;
    };

    #[cfg(not(unix))]
    let terminate = std::future::pending::<()>();

    tokio::select! {
        _ = ctrl_c => {},
        _ = terminate => {},
    }
    tracing::info!("shutdown signal received; draining in-flight requests");
}
```

---

## 3. Fast Integration Test Helpers with `oneshot`

Because `oneshot` consumes the router, clone the router when sending multiple requests in one test:

```rust
use axum::{
    body::{to_bytes, Body},
    http::{header, Method, Request, StatusCode},
    Router,
};
use serde::de::DeserializeOwned;
use serde::Serialize;
use tower::ServiceExt;

pub async fn post_json<B: Serialize, R: DeserializeOwned>(
    app: &Router,
    uri: &str,
    body: &B,
) -> (StatusCode, R) {
    let req = Request::builder()
        .method(Method::POST)
        .uri(uri)
        .header(header::CONTENT_TYPE, "application/json")
        .body(Body::from(serde_json::to_vec(body).unwrap()))
        .unwrap();

    let res = app.clone().oneshot(req).await.unwrap();
    let status = res.status();
    let bytes = to_bytes(res.into_body(), 1024 * 1024).await.unwrap();
    let parsed = serde_json::from_slice(&bytes).expect("valid JSON response");
    (status, parsed)
}
```
