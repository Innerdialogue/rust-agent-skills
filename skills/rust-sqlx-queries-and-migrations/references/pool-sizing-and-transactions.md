# Connection Pool Sizing & Transaction Patterns Reference

## 1. Pool Sizing Guidelines (`PgPoolOptions`)

| Parameter | Typical Starting Point | Why It Matters |
|---|---|---|
| `max_connections` | `10`–`25` per service replica | Total connections across all replicas + migrations + admin must stay below Postgres `max_connections` (or PgBouncer pool size). |
| `min_connections` | `2`–`5` | Keeps warm connections ready without idling excessive slots during low traffic. |
| `acquire_timeout` | `3s`–`5s` | Fail fast with a clean `503` when the pool is saturated instead of piling up queued requests until HTTP timeouts fire. |
| `idle_timeout` | `5m` (`300s`) | Reclaims burst connections after traffic spikes. |
| `max_lifetime` | `30m` (`1800s`) | Rotates connections cleanly behind cloud proxies/load balancers (RDS Proxy, PgBouncer, Cloud SQL). |

### Formula Check

```text
(replicas * max_connections) + background_workers + admin_headroom < db_max_connections
```

If you run behind **PgBouncer in transaction pooling mode**, disable SQLx's prepared statement cache (`PgConnectOptions::statement_cache_capacity(0)`) so prepared statements do not collide across pooled backend connections.

---

## 2. Writing Helpers That Accept Either a Pool or a Transaction

Use `impl sqlx::PgExecutor<'_>` (or `impl sqlx::Acquire<'_, Database = Postgres>`) so repository functions compose seamlessly inside or outside a transaction:

```rust
use sqlx::{PgExecutor, Postgres};
use uuid::Uuid;

pub async fn insert_audit_event<'e, E>(
    executor: E,
    actor_id: Uuid,
    action: &str,
) -> Result<(), sqlx::Error>
where
    E: PgExecutor<'e>,
{
    sqlx::query!(
        "INSERT INTO audit_events (actor_id, action) VALUES ($1, $2)",
        actor_id,
        action
    )
    .execute(executor)
    .await?;
    Ok(())
}

// Call with &pool OR with &mut *tx:
// insert_audit_event(&pool, actor_id, "login").await?;
// insert_audit_event(&mut *tx, actor_id, "order_paid").await?;
```

---

## 3. Mapping PostgreSQL Error Codes Cleanly

Inspect `sqlx::Error::Database` by SQLSTATE code instead of matching error message text:

```rust
pub fn is_unique_violation(err: &sqlx::Error) -> bool {
    err.as_database_error()
        .and_then(|db_err| db_err.code())
        .is_some_and(|code| code == "23505")
}

pub fn is_foreign_key_violation(err: &sqlx::Error) -> bool {
    err.as_database_error()
        .and_then(|db_err| db_err.code())
        .is_some_and(|code| code == "23503")
}
```
