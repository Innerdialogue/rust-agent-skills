---
name: rust-sqlx-queries-and-migrations
description: Write safe, production-grade database code in Rust with SQLx. Use when authoring parameterized or compile-time checked sqlx::query! / query_as! queries, setting up offline .sqlx mode for CI, sizing PgPoolOptions connection pools, structuring transactions without holding locks across I/O, or planning forward-only expand-contract schema migrations.
---

# Rust SQLx Queries and Migrations

Write SQLx data-access code that is injection-proof, checked against the real schema at compile time, bounded in connection-pool pressure, and safe for zero-downtime deployments.

**Core principle:** treat SQL as typed code verified against your schema, keep transactions short and local to database work, and evolve schemas with forward-only expand-contract migrations.

## When to Use (and When Not To)

- **Use this skill** when writing or reviewing `sqlx` queries, configuring `PgPoolOptions`/`MySqlPoolOptions`/`SqlitePoolOptions`, wiring transactions, setting up `cargo sqlx prepare` offline builds, or authoring SQLx migrations.
- **Do not use this skill** for:
  - HTTP handler routing or error serialization (use an Axum service design skill).
  - Password hashing or RBAC design (use an auth/session security skill).

## Imperative Rules

1. **Always parameterize user input; never interpolate values into SQL strings.** Use `sqlx::query!` / `sqlx::query_as!` (or `.bind(...)` / `QueryBuilder::push_bind(...)` for dynamic filters). Never pass `format!("... {user_input} ...")` to `sqlx::query`.
2. **Use compile-time checked `query!` / `query_as!` with committed `.sqlx/` offline metadata.** Run `cargo sqlx prepare --workspace` after query or schema changes, commit `.sqlx/`, and build in CI with `SQLX_OFFLINE=true` so CI does not require a live database.
3. **Configure `PgPoolOptions` explicitly.** Never rely on unbounded/default timeouts in production; set `max_connections`, `acquire_timeout`, `idle_timeout`, and `max_lifetime`.
4. **Pass `&mut *tx` into transactional queries and commit explicitly.** Keep transactions strictly scoped to database reads/writes—never hold an open `Transaction` across outbound HTTP calls, queue publishes, or sleeps.
5. **Write forward-only expand-contract migrations.** Never edit a migration file that has already been applied to staging or production (SQLx checksum verification will fail). Split destructive changes (renames, drops, type changes) across multi-step deployments.
6. **Guard against N+1 queries and unbounded `SELECT`s.** Always enforce `LIMIT` on list endpoints and batch lookups with `= ANY($1)` (Postgres) rather than looping `fetch_one` per ID.

## Concrete Before / After Patterns

### 1. Parameterized compile-time checked query vs string interpolation

**Before** — SQL injection vulnerability and zero compile-time column/type verification:

```rust
pub async fn find_by_email(pool: &PgPool, email: &str) -> Result<Option<UserRow>, sqlx::Error> {
    let sql = format!("SELECT id, email FROM users WHERE email = '{email}'");
    sqlx::query_as(&sql).fetch_optional(pool).await
}
```

**After** — compile-time checked, parameterized `query_as!`:

```rust
use sqlx::PgPool;
use uuid::Uuid;

pub struct UserRow {
    pub id: Uuid,
    pub email: String,
}

pub async fn find_by_email(pool: &PgPool, email: &str) -> Result<Option<UserRow>, sqlx::Error> {
    sqlx::query_as!(
        UserRow,
        r#"
        SELECT id, email
        FROM users
        WHERE email = $1
        "#,
        email
    )
    .fetch_optional(pool)
    .await
}
```

### 2. Explicit `PgPoolOptions` sizing instead of defaults

**Before** — default pool settings hide connection-starvation hangs and stale TCP connections:

```rust
let pool = PgPool::connect(&database_url).await?;
```

**After** — explicit pool bounds and lifecycle limits:

```rust
use std::time::Duration;
use sqlx::postgres::PgPoolOptions;

pub async fn build_pool(database_url: &str) -> Result<sqlx::PgPool, sqlx::Error> {
    PgPoolOptions::new()
        .max_connections(20)
        .min_connections(2)
        .acquire_timeout(Duration::from_secs(5))
        .idle_timeout(Duration::from_secs(300))
        .max_lifetime(Duration::from_secs(1800))
        .connect(database_url)
        .await
}
```

### 3. Short transactions with `&mut *tx` (never spanning HTTP calls)

**Before** — holding a PostgreSQL row lock and pool connection open while calling an external payment API:

```rust
let mut tx = pool.begin().await?;
sqlx::query!("UPDATE orders SET status = 'pending' WHERE id = $1", order_id)
    .execute(&mut *tx)
    .await?;
// BAD: external network call inside DB transaction starves pool & holds locks!
let charge = payment_client.charge(order_id).await?;
sqlx::query!("UPDATE orders SET status = 'paid', charge_id = $2 WHERE id = $1", order_id, charge.id)
    .execute(&mut *tx)
    .await?;
tx.commit().await?;
```

**After** — split into two short transactions around the external call (or use a transactional outbox):

```rust
// 1. Short transaction: mark pending and commit before network I/O
{
    let mut tx = pool.begin().await?;
    sqlx::query!("UPDATE orders SET status = 'pending' WHERE id = $1", order_id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
}

// 2. External I/O with zero DB connections or row locks held
let charge = payment_client.charge(order_id).await?;

// 3. Short transaction: record outcome
{
    let mut tx = pool.begin().await?;
    sqlx::query!(
        "UPDATE orders SET status = 'paid', charge_id = $2 WHERE id = $1",
        order_id,
        charge.id
    )
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
}
```

### 4. Dynamic filtering safely with `QueryBuilder`

When query clauses are genuinely dynamic, use `sqlx::QueryBuilder` and `push_bind`—never string concatenation:

```rust
use sqlx::{PgPool, Postgres, QueryBuilder};

pub async fn search_orders(
    pool: &PgPool,
    status: Option<&str>,
    limit: i64,
) -> Result<Vec<OrderSummary>, sqlx::Error> {
    let mut qb: QueryBuilder<Postgres> =
        QueryBuilder::new("SELECT id, status, total_cents FROM orders WHERE 1=1");

    if let Some(status) = status {
        qb.push(" AND status = ").push_bind(status);
    }
    qb.push(" ORDER BY created_at DESC LIMIT ")
        .push_bind(limit.clamp(1, 200));

    qb.build_query_as::<OrderSummary>().fetch_all(pool).await
}
```

Details on pool sizing formulas and transaction patterns: [references/pool-sizing-and-transactions.md](references/pool-sizing-and-transactions.md).
Details on `.sqlx/` offline workflow and expand-contract migrations: [references/offline-mode-and-migrations.md](references/offline-mode-and-migrations.md).

## Common Anti-Patterns

- **Interpolating dynamic column names or `ORDER BY` directly from user input.** Even if values use `push_bind`, `ORDER BY` columns/directions must be mapped through a strict Rust `enum` allowlist (`match sort { Sort::CreatedAt => "created_at" }`).
- **Editing an existing applied migration file.** Breaks `_sqlx_migrations` checksum validation on every environment where it already ran.
- **Running `CREATE INDEX` without `CONCURRENTLY` on large live Postgres tables.** Acquires a `SHARE` lock that blocks writes until index creation finishes.
- **Forgetting `tx.commit().await?`.** Dropping a `Transaction` silently rolls back; never assume statements persisted without committing.
- **Sizing `max_connections` to hundreds per replica.** Exceeds PostgreSQL `max_connections` when horizontally scaled and degrades throughput via context-switch contention.
- **Wrapping `sqlx::Error` blindly into HTTP 500.** Inspect `err.as_database_error()` for unique-violation (`23505`) or FK-violation (`23503`) codes to return clean `409 Conflict` / `400` responses.

## Stop Rules

Stop and ask the user before proceeding when:

- **Destructive schema change requested in one step:** dropping a column/table, renaming a column in place, or tightening a column to `NOT NULL` on a live table can break running replicas; confirm whether an expand-contract multi-release migration is required.
- **No database available to run `cargo sqlx prepare`:** if you add or modify `query!` macros without a live schema to regenerate `.sqlx/`, stop and inform the user that `SQLX_OFFLINE=true` will fail until `cargo sqlx prepare` is run against the updated schema.
- **Transaction boundary spans external side effects:** if strong consistency between DB writes and external APIs/queues is required, confirm whether to implement a transactional outbox rather than a distributed lock.

## Verification Checklist

- [ ] Zero SQL string interpolation of untrusted values (`query!`, `query_as!`, `.bind()`, or `QueryBuilder::push_bind`)
- [ ] Dynamic `ORDER BY` / identifiers mapped through an exhaustive Rust `enum` allowlist
- [ ] `PgPoolOptions` sets explicit `max_connections`, `acquire_timeout`, `idle_timeout`, and `max_lifetime`
- [ ] No `Transaction` is held open across HTTP/RPC calls or sleeps; every write transaction ends with `tx.commit().await?`
- [ ] Unique/FK constraint errors mapped cleanly via `err.as_database_error()`
- [ ] `.sqlx/` metadata regenerated with `cargo sqlx prepare --workspace` and verified with `SQLX_OFFLINE=true cargo check --all-targets`
- [ ] Migrations are forward-only, never edit previously applied files, and avoid blocking DDL on live tables
