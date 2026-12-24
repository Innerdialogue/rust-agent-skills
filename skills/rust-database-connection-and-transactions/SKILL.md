---
name: rust-database-connection-and-transactions
description: Design correct database access in Rust services - draw transaction boundaries around one atomic unit of work, choose isolation levels deliberately and retry serialization failures, make retried writes safe with idempotency keys, prevent lost updates with optimistic concurrency checks or row locks, eliminate N+1 query patterns with joins or batched IN queries, and keep pools and transactions in repository layers instead of pure domain logic. Use when writing multi-statement writes, handling concurrent updates to the same rows, processing retried requests or messages, seeing query counts grow with result size, or finding database handles threaded through business logic.
---

# Rust Database Connections and Transactions

## Overview

Most database correctness bugs in services are about boundaries and concurrency rather than SQL syntax: a write split across two statements without a transaction, two requests updating the same row and one overwriting the other, a retried request charging twice, or a loop that runs one query per row. Connection pools and transactions are infrastructure; domain logic should not know about them.

**Core principle:** one business operation equals one atomic unit of work, concurrent writers must not silently overwrite each other, retries must be safe, and database access stays behind a repository boundary.

## When to Use

- Writing several related inserts or updates that must succeed or fail together.
- Concurrent requests that read, modify, and write the same rows (balances, stock, counters, workflow state).
- Endpoints or consumers that may receive the same request more than once.
- Latency or database load that grows with the number of returned rows (N+1 queries).
- Domain functions that take a pool, connection, or transaction parameter.

**When NOT to use:** for SQLx-specific query macros, offline mode, pool sizing, or migrations, use the SQLx queries and migrations skill. Simple single-statement reads rarely need explicit transactions.

## Rules

1. **Wrap one unit of work in one transaction.** Begin, perform all related reads and writes, then `commit`. If anything fails, drop or roll back the transaction so nothing is partially applied.
2. **Keep transactions short.** Never hold a transaction open across HTTP calls, queue publishes, user interaction, or sleeps; it holds locks and a pooled connection.
3. **Know your isolation level.** PostgreSQL defaults to `READ COMMITTED`, where a read-modify-write can lose updates. Use explicit row locks, optimistic version checks, or `SERIALIZABLE` with retries when correctness requires it.
4. **Retry whole transactions on serialization failures and deadlocks** (for example PostgreSQL `40001` and `40P01`), with a bounded retry count.
5. **Make retried operations idempotent.** Store an idempotency key with a unique constraint and return the original result on duplicates.
6. **Prevent lost updates.** Use `UPDATE ... SET version = version + 1 WHERE id = $1 AND version = $2` and check affected rows, or lock rows with `SELECT ... FOR UPDATE` inside the transaction.
7. **Eliminate N+1 queries.** Load related rows with a join or a single `WHERE id = ANY($1)` query, then group in memory.
8. **Keep pools and transactions out of pure domain logic.** Domain code takes and returns data; repository or service layers own connections and transaction lifecycle.
9. **Use one connection or transaction for all statements in a unit of work.** Running them through the pool separately can use different connections and breaks atomicity.

## Transaction boundary

```rust
use sqlx::PgPool;

pub async fn transfer(pool: &PgPool, from: i64, to: i64, amount: i64) -> Result<(), sqlx::Error> {
    let mut tx = pool.begin().await?;

    let updated = sqlx::query("UPDATE accounts SET balance = balance - $1 WHERE id = $2 AND balance >= $1")
        .bind(amount)
        .bind(from)
        .execute(&mut *tx)
        .await?
        .rows_affected();
    if updated == 0 {
        return Err(sqlx::Error::Protocol("insufficient funds or unknown account".into()));
        // tx is dropped here and rolled back.
    }

    sqlx::query("UPDATE accounts SET balance = balance + $1 WHERE id = $2")
        .bind(amount)
        .bind(to)
        .execute(&mut *tx)
        .await?;

    tx.commit().await?;
    Ok(())
}
```

Returning early without committing drops `tx`, which rolls back. The conditional `UPDATE` checks the balance and debits in one statement, so concurrent transfers cannot overdraw.

## Optimistic concurrency

```rust
use sqlx::PgPool;

#[derive(Debug, PartialEq, Eq)]
pub enum SaveResult {
    Saved,
    Conflict,
}

pub async fn save_title(pool: &PgPool, id: i64, title: &str, expected_version: i64) -> Result<SaveResult, sqlx::Error> {
    let rows = sqlx::query("UPDATE posts SET title = $1, version = version + 1 WHERE id = $2 AND version = $3")
        .bind(title)
        .bind(id)
        .bind(expected_version)
        .execute(pool)
        .await?
        .rows_affected();
    Ok(if rows == 1 { SaveResult::Saved } else { SaveResult::Conflict })
}
```

A `Conflict` means another writer changed the row; the caller reloads and decides whether to retry or report the conflict.

## Idempotency keys

```sql
CREATE TABLE payments (
    id              BIGSERIAL PRIMARY KEY,
    idempotency_key TEXT NOT NULL UNIQUE,
    account_id      BIGINT NOT NULL,
    amount_cents    BIGINT NOT NULL
);
```

```rust
use sqlx::PgPool;

pub async fn record_payment(pool: &PgPool, key: &str, account_id: i64, amount_cents: i64) -> Result<i64, sqlx::Error> {
    // Insert once; on a duplicate key return the existing row's id.
    let id: i64 = sqlx::query_scalar(
        "INSERT INTO payments (idempotency_key, account_id, amount_cents) VALUES ($1, $2, $3) \
         ON CONFLICT (idempotency_key) DO UPDATE SET idempotency_key = EXCLUDED.idempotency_key \
         RETURNING id",
    )
    .bind(key)
    .bind(account_id)
    .bind(amount_cents)
    .fetch_one(pool)
    .await?;
    Ok(id)
}
```

The no-op `DO UPDATE` lets `RETURNING` produce the existing row. Also verify that a repeated key carries the same request parameters; otherwise reject it as a conflict.

## N+1 queries

Before (one query per order):

```rust
use sqlx::PgPool;

pub async fn item_counts_slow(pool: &PgPool, order_ids: &[i64]) -> Result<Vec<i64>, sqlx::Error> {
    let mut counts = Vec::with_capacity(order_ids.len());
    for id in order_ids {
        let c: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM order_items WHERE order_id = $1")
            .bind(id)
            .fetch_one(pool)
            .await?;
        counts.push(c);
    }
    Ok(counts)
}
```

After (one query for all orders):

```rust
use sqlx::PgPool;

pub async fn item_counts(pool: &PgPool, order_ids: &[i64]) -> Result<Vec<(i64, i64)>, sqlx::Error> {
    sqlx::query_as::<_, (i64, i64)>(
        "SELECT order_id, COUNT(*) FROM order_items WHERE order_id = ANY($1) GROUP BY order_id",
    )
    .bind(order_ids)
    .fetch_all(pool)
    .await
}
```

Orders with no items are absent from the result; fill in zero in memory if needed.

## Keep the database out of domain logic

```rust
// Domain logic: pure, testable without a database.
#[derive(Debug, PartialEq, Eq)]
pub struct Account {
    pub balance: i64,
}

pub fn withdraw(account: &Account, amount: i64) -> Result<Account, &'static str> {
    if amount <= 0 {
        return Err("amount must be positive");
    }
    if account.balance < amount {
        return Err("insufficient funds");
    }
    Ok(Account { balance: account.balance - amount })
}
```

The repository loads the row (with a lock or version), calls the domain function, and writes the result inside one transaction.

More: [references/transactions-and-isolation.md](references/transactions-and-isolation.md) and [references/idempotency-and-concurrency.md](references/idempotency-and-concurrency.md).

## Anti-patterns

- Related writes executed as separate auto-commit statements.
- Transactions held open while calling external services.
- Read-modify-write in application code under `READ COMMITTED` without locking or version checks.
- Catching serialization failures and giving up, or retrying forever.
- Retrying non-idempotent writes without an idempotency key or unique constraint.
- Checking for an existing idempotency key and then inserting in a separate statement without a unique constraint (race).
- Querying inside a loop over result rows.
- Passing `&PgPool` or `&mut Transaction` into domain rules.
- Using different pooled connections for statements that belong to one transaction.

## Stop Rules

- Stop and ask before changing isolation levels globally, adding locks to hot tables, or changing uniqueness constraints on production tables.
- If idempotency keys or versions require schema changes, confirm the migration plan first.
- If a transaction must coordinate with external side effects (payments, emails, messages), confirm the consistency approach (outbox, saga) before implementing.

## Verification Checklist

- [ ] Each business operation commits or rolls back as one unit
- [ ] No transaction spans external I/O
- [ ] Concurrent updates are protected by version checks, row locks, or serializable transactions with retries
- [ ] Retried requests and messages cannot apply the same write twice
- [ ] Affected-row counts are checked for conditional updates
- [ ] No per-row queries inside loops over result sets
- [ ] Domain logic has no pool, connection, or transaction parameters
- [ ] Integration tests cover concurrent updates, duplicate requests, and rollback on failure
- [ ] `cargo test` passes

## References

- [references/transactions-and-isolation.md](references/transactions-and-isolation.md): transaction scope, isolation levels, locking, serialization retries, and repository boundaries.
- [references/idempotency-and-concurrency.md](references/idempotency-and-concurrency.md): idempotency keys, optimistic vs pessimistic concurrency, N+1 elimination, and concurrency tests.
