# gRPC (`tonic`) Hygiene Reference

## Domain Error to `tonic::Code` Mapping

| Condition | `tonic::Code` | Safe for Client Retry? |
|---|---|---|
| Malformed request / failed validation | `InvalidArgument` | No |
| Missing entity | `NotFound` | No |
| Unauthenticated / missing or expired token | `Unauthenticated` | Only after token refresh |
| Authenticated but lacks permission | `PermissionDenied` | No |
| Duplicate unique key / already exists | `AlreadyExists` | No |
| State machine precondition not met | `FailedPrecondition` | No |
| Rate limit / quota exceeded | `ResourceExhausted` | Yes (with backoff) |
| Upstream timeout / deadline exceeded | `DeadlineExceeded` | Idempotent ops only |
| Transient DB / dependency outage | `Unavailable` | Yes (bounded backoff + jitter) |
| Unexpected bug / unmapped storage error | `Internal` | Only if idempotent |

**Rule:** Never put raw `sqlx::Error`, file paths, or stack traces into `Status::message`. Log them server-side with `tracing::error!` and return a generic message.

## Server and Client Deadlines

```rust
use std::time::Duration;
use tonic::transport::{Endpoint, Server};

// Server: enforce global request timeout and concurrency cap.
Server::builder()
    .timeout(Duration::from_secs(30))
    .concurrency_limit_per_connection(128)
    .add_service(my_service)
    .serve_with_shutdown(addr, shutdown_signal())
    .await?;

// Client: explicit connect + request timeouts; reuse one cloned Channel across tasks.
let channel = Endpoint::from_shared("https://orders.internal:50051")?
    .connect_timeout(Duration::from_secs(3))
    .timeout(Duration::from_secs(10))
    .tcp_keepalive(Some(Duration::from_secs(30)))
    .connect()
    .await?;
```

Note: `tonic::transport::Channel` is cheap to `Clone` and multiplexes over HTTP/2 — create it once and share it rather than reconnecting per RPC.

## Protobuf Backward-Compatibility Checklist

- [ ] Never change an existing field's tag number.
- [ ] Never reuse a deleted tag number or field name — add `reserved 4, 7; reserved "legacy_name";`.
- [ ] Never change a field's wire type (e.g. `string` <-> `bytes` or `int32` <-> `fixed32`).
- [ ] Always define enum value `0` as `<ENUM_NAME>_UNSPECIFIED = 0;` so unset proto3 fields are unambiguous.
- [ ] Treat unknown enum values defensively in Rust (`TryFrom<i32>`) instead of panicking.
- [ ] Prefer streaming or pagination over raising `max_decoding_message_size` to tens of megabytes.
