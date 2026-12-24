# GraphQL (`async-graphql`) Hygiene Reference

## Implementing a Batched `DataLoader`

```rust
use async_graphql::dataloader::Loader;
use std::collections::HashMap;
use uuid::Uuid;

pub struct UserLoader {
    pub pool: sqlx::PgPool,
}

impl Loader<Uuid> for UserLoader {
    type Value = User;
    type Error = std::sync::Arc<sqlx::Error>;

    async fn load(&self, keys: &[Uuid]) -> Result<HashMap<Uuid, Self::Value>, Self::Error> {
        let rows: Vec<User> = sqlx::query_as(
            "SELECT id, email, display_name FROM users WHERE id = ANY($1)"
        )
        .bind(keys)
        .fetch_all(&self.pool)
        .await
        .map_err(std::sync::Arc::new)?;

        Ok(rows.into_iter().map(|u| (u.id, u)).collect())
    }
}
```

**Key rules:**
- Return a `HashMap<K, V>` keyed by the exact input keys; missing keys simply resolve to `None` in `load_one`.
- Wrap non-`Clone` errors in `Arc<E>` because `Loader::Error` must be `Clone + Send + Sync`.
- Instantiate `DataLoader::new(UserLoader { pool }, tokio::spawn)` **inside the HTTP handler per request**, never inside `Schema::build(...).data(...)`.

## Structured Resolver Errors with `ErrorExtensions`

```rust
use async_graphql::{Error, ErrorExtensions};

#[derive(Debug, thiserror::Error)]
pub enum GqlError {
    #[error("resource not found")]
    NotFound,
    #[error("forbidden")]
    Forbidden,
    #[error("internal server error")]
    Internal,
}

impl ErrorExtensions for GqlError {
    fn extend(&self) -> Error {
        Error::new(self.to_string()).extend_with(|_err, e| {
            let code = match self {
                Self::NotFound => "NOT_FOUND",
                Self::Forbidden => "FORBIDDEN",
                Self::Internal => "INTERNAL_SERVER_ERROR",
            };
            e.set("code", code);
        })
    }
}
```

## Production Schema Hardening Checklist

- [ ] `.limit_depth(N)` set (typical starting point: `8`–`12`)
- [ ] `.limit_complexity(M)` set (typical starting point: `200`–`500`), with custom `#[graphql(complexity = ...)]` on expensive paginated list fields
- [ ] `.limit_recursive_depth(R)` set for recursive fragments
- [ ] `.disable_introspection()` enabled in production unless the API is intentionally public
- [ ] Body size limit enforced on the HTTP `/graphql` route (e.g. `DefaultBodyLimit::max(64 * 1024)`)
- [ ] Every list field enforces a hard max `limit` argument (e.g. `<= 100`)
