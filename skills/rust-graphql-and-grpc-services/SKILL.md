---
name: rust-graphql-and-grpc-services
description: Build resilient tonic gRPC services and async-graphql APIs in Rust with explicit deadlines, accurate tonic::Code error mapping, bounded streaming backpressure, backward-compatible protobuf schemas, per-request DataLoaders to prevent N+1 queries, depth/complexity limits, and panic-free resolvers. Use when designing, implementing, or auditing Rust gRPC or GraphQL services.
---

# Rust GraphQL and gRPC Services

## Overview

gRPC (`tonic`) and GraphQL (`async-graphql`) expose distinct failure modes from REST: missing gRPC deadlines and unbounded stream channels cause cascading hangs and OOMs; naive GraphQL resolvers trigger N+1 database storms and exponential query DoS.

**Core principle:** enforce deadlines, bounded streams, and accurate status codes on `tonic` boundaries; enforce per-request `DataLoader` batching, depth/complexity limits, and panic-free error handling on `async-graphql` schemas.

## When to Use

- Building or reviewing `tonic` gRPC servers, clients, or `.proto` schemas.
- Building or reviewing `async-graphql` schemas, resolvers, or `DataLoader` implementations.
- Diagnosing gRPC memory growth on streams, generic `Status::internal` errors, or GraphQL N+1 latency spikes.

**When NOT to use:**
- Plain REST/JSON `axum` services without gRPC or GraphQL (use `rust-axum-service-design`).

## `tonic` gRPC Rules

1. **Set explicit deadlines on both client and server.** Configure `Server::builder().timeout(Duration::from_secs(30))` on the server and `Endpoint::from_shared(url)?.connect_timeout(...).timeout(...)` (or per-call `req.set_timeout(...)`) on the client.
2. **Map domain errors to accurate `tonic::Code` statuses.** Never collapse every error into `Status::internal(err.to_string())`. Map validation to `InvalidArgument`, missing entities to `NotFound`, authz to `PermissionDenied`, conflicts to `AlreadyExists`, and sanitize `Internal` messages so DB/stack details never cross the wire.
3. **Use bounded channels for server streaming.** Drive `ReceiverStream` from `tokio::sync::mpsc::channel(capacity)` (e.g. 16–64), never `unbounded_channel()`. When a slow client stops reading, `.send().await` applies backpressure and exits cleanly when the receiver drops.
4. **Preserve protobuf wire compatibility.** Never renumber or reuse deleted field tags (mark them `reserved`), never change a field's wire type, and keep new fields additive/optional.

## `async-graphql` Rules

1. **Batch relational lookups with per-request `DataLoader`.** Never run a SQL query per item inside a child resolver. Instantiate `DataLoader::new(loader, tokio::spawn)` **per HTTP request** (attached to the request's `data(...)`) so in-memory caches never leak across users or serve stale data across requests.
2. **Always enforce `limit_depth` and `limit_complexity`.** Unbounded GraphQL queries allow deeply nested cyclic traversals that exhaust CPU and memory.
3. **Disable introspection in production unless intentionally public.** Call `.disable_introspection()` on `Schema::build` in production builds (keep enabled in dev/staging if needed).
4. **Never panic inside resolvers.** Return `async_graphql::Result<T>` with structured error codes via `ErrorExtensions`; never call `.unwrap()` on `ctx.data()`, DB results, or user inputs.

## Before / After Patterns

### 1. `tonic` Bounded Streaming + Domain Error Mapping

```rust
// BEFORE: unbounded_channel OOMs on slow clients; raw DB error leaked as Internal.
let (tx, rx) = tokio::sync::mpsc::unbounded_channel();
tokio::spawn(async move {
    for item in fetch_all().await.unwrap() {
        let _ = tx.send(Ok(item)); // never slows down, never stops on disconnect
    }
});
```

```rust
// AFTER: bounded channel applies backpressure and stops cleanly on client disconnect.
use tokio::sync::mpsc;
use tokio_stream::wrappers::ReceiverStream;
use tonic::{Code, Status};

fn map_domain_error(err: DomainError) -> Status {
    match err {
        DomainError::InvalidInput(msg) => Status::invalid_argument(msg),
        DomainError::NotFound => Status::not_found("resource not found"),
        DomainError::Conflict => Status::already_exists("resource already exists"),
        DomainError::Forbidden => Status::permission_denied("access denied"),
        DomainError::Storage(inner) => {
            tracing::error!(error = %inner, "internal storage error");
            Status::new(Code::Internal, "internal server error")
        }
    }
}

async fn stream_events(&self) -> Result<ReceiverStream<Result<EventProto, Status>>, Status> {
    let (tx, rx) = mpsc::channel(32); // bounded backpressure
    let repo = self.repo.clone();

    tokio::spawn(async move {
        let mut rows = repo.stream_events();
        while let Some(res) = rows.next().await {
            let item = res.map(EventProto::from).map_err(map_domain_error);
            if tx.send(item).await.is_err() {
                break; // client disconnected; stop producing immediately
            }
        }
    });

    Ok(ReceiverStream::new(rx))
}
```

### 2. `async-graphql` Hardened Schema + Per-Request `DataLoader`

```rust
// BEFORE: no depth/complexity limits; N+1 SQL query inside Author resolver.
let schema = Schema::build(QueryRoot, MutationRoot, EmptySubscription).finish();

#[async_graphql::Object]
impl Post {
    async fn author(&self, ctx: &Context<'_>) -> async_graphql::Result<User> {
        let pool = ctx.data::<sqlx::PgPool>()?;
        // Runs 1 SQL query PER POST (N+1 storm)!
        Ok(sqlx::query_as("SELECT * FROM users WHERE id = $1").bind(self.author_id).fetch_one(pool).await?)
    }
}
```

```rust
// AFTER: hardened schema limits + per-request DataLoader batching.
use async_graphql::{Context, EmptySubscription, Schema, dataloader::DataLoader};

pub fn build_schema(is_prod: bool) -> AppSchema {
    let mut builder = Schema::build(QueryRoot, MutationRoot, EmptySubscription)
        .limit_depth(8)
        .limit_complexity(250);
    if is_prod {
        builder = builder.disable_introspection();
    }
    builder.finish()
}

// Per-request execution: fresh DataLoader prevents cross-request cache leaks.
pub async fn handle_graphql(
    schema: &AppSchema,
    pool: sqlx::PgPool,
    req: async_graphql::Request,
) -> async_graphql::Response {
    let user_loader = DataLoader::new(UserLoader { pool }, tokio::spawn);
    schema.execute(req.data(user_loader)).await
}

#[async_graphql::Object]
impl Post {
    async fn author(&self, ctx: &Context<'_>) -> async_graphql::Result<Option<User>> {
        let loader = ctx.data::<DataLoader<UserLoader>>()?;
        loader.load_one(self.author_id).await
    }
}
```

Complete `tonic` status mapping table, deadline propagation, and protobuf evolution rules: [references/grpc-tonic-hygiene.md](references/grpc-tonic-hygiene.md).

Complete `async-graphql` `Loader` implementation, complexity tuning, and resolver error-extension patterns: [references/graphql-async-graphql-hygiene.md](references/graphql-async-graphql-hygiene.md).

## Common Anti-Patterns

| Anti-Pattern | Failure Mode | Fix |
|---|---|---|
| `mpsc::unbounded_channel()` in gRPC streaming | Slow client causes unbounded server memory growth (OOM) | Use `mpsc::channel(cap)` and break when `tx.send(...).await.is_err()` |
| `Status::internal(err.to_string())` for all errors | Clients retry non-retryable bugs; leaks SQL/internal paths | Map each domain error to its exact `tonic::Code` and sanitize `Internal` |
| Reusing a deleted protobuf tag number | Silent wire corruption between old and new deployments | Mark removed tags and names `reserved` forever |
| Sharing one `DataLoader` in `Schema::data(...)` globally | Leaks User A's cached rows to User B and serves stale data forever | Construct `DataLoader` per request via `req.data(loader)` |
| Omitting `limit_depth` / `limit_complexity` | Cyclic query (`user { friends { friends { ... } } }`) DoSes server | Always set explicit depth and complexity caps on `Schema::build` |
| Returning `Err(sqlx_err.into())` directly in GraphQL resolvers | Exposes table names, constraints, and SQL state to clients | Convert domain/DB errors into sanitized `async_graphql::Error` with `ErrorExtensions` |

## Stop Rules

Stop and ask the user before proceeding if:
- **Breaking `.proto` changes are requested:** Removing, renaming, or changing the wire type of an existing proto field breaks deployed clients; confirm versioning strategy (new field tag or `v2` package) before editing.
- **GraphQL introspection policy is unclear:** Public developer APIs or internal GraphiQL playgrounds may intentionally require introspection in production; confirm before disabling.
- **Streaming message size exceeds defaults:** `tonic` defaults to a 4 MiB message limit; confirm before raising `max_decoding_message_size` rather than chunking into a stream.

## Verification Checklist

- [ ] `tonic` servers and clients configure explicit connect and request timeouts
- [ ] Domain errors map cleanly to `tonic::Code` without leaking internal error strings
- [ ] All gRPC streams use bounded channels and exit on receiver drop
- [ ] `.proto` edits preserve existing field numbers/types and mark removed fields `reserved`
- [ ] GraphQL schemas set `limit_depth` and `limit_complexity` (and `disable_introspection` in prod when appropriate)
- [ ] Relational GraphQL resolvers batch through per-request `DataLoader` instances
- [ ] Resolvers contain zero `.unwrap()` / `.expect()` calls on untrusted input, context, or I/O
