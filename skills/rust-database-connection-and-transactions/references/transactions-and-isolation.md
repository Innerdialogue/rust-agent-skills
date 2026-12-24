# Transactions and Isolation

## Scope of a transaction

A transaction should cover exactly the statements that must be atomic for one business operation.

| Too small | Right | Too large |
|---|---|---|
| Debit committed, then credit fails | Debit and credit in one transaction | Transaction opened at request start and held while calling a payment provider |

```rust
use sqlx::{PgPool, Postgres, Transaction};

pub async fn move_stock(pool: &PgPool, sku: &str, qty: i32) -> Result<(), sqlx::Error> {
    let mut tx: Transaction<'_, Postgres> = pool.begin().await?;
    reserve(&mut tx, sku, qty).await?;
    record_movement(&mut tx, sku, qty).await?;
    tx.commit().await
}

async fn reserve(tx: &mut Transaction<'_, Postgres>, sku: &str, qty: i32) -> Result<(), sqlx::Error> {
    let rows = sqlx::query("UPDATE stock SET available = available - $1 WHERE sku = $2 AND available >= $1")
        .bind(qty)
        .bind(sku)
        .execute(&mut **tx)
        .await?
        .rows_affected();
    if rows == 0 {
        return Err(sqlx::Error::Protocol("insufficient stock".into()));
    }
    Ok(())
}

async fn record_movement(tx: &mut Transaction<'_, Postgres>, sku: &str, qty: i32) -> Result<(), sqlx::Error> {
    sqlx::query("INSERT INTO stock_movements (sku, qty) VALUES ($1, $2)")
        .bind(sku)
        .bind(-qty)
        .execute(&mut **tx)
        .await?;
    Ok(())
}
```

Helper functions that participate in a transaction take the transaction (or a generic executor), not the pool, so they cannot accidentally run outside it.

## Isolation levels

| Level | Prevents | Still possible | Notes |
|---|---|---|---|
| Read uncommitted | Nothing beyond dirty writes in practice | Dirty reads (in engines that allow them) | PostgreSQL treats it as read committed |
| Read committed | Dirty reads | Non-repeatable reads, lost updates in read-modify-write | PostgreSQL and many engines default here |
| Repeatable read | Non-repeatable reads | Write skew (depending on engine) | Snapshot-based in PostgreSQL; conflicts abort |
| Serializable | All anomalies equivalent to some serial order | Serialization failures that must be retried | Highest safety, more aborts under contention |

Set the level per transaction when the default is not enough:

```rust
use sqlx::PgPool;

pub async fn begin_serializable(pool: &PgPool) -> Result<sqlx::Transaction<'_, sqlx::Postgres>, sqlx::Error> {
    pool.begin_with("BEGIN ISOLATION LEVEL SERIALIZABLE").await
}
```

## Lost update example

Two requests each read stock = 10, compute 9, and write 9. One decrement is lost.

Fixes:

- **Atomic update:** `UPDATE stock SET available = available - 1 WHERE sku = $1 AND available > 0`.
- **Row lock:** `SELECT available FROM stock WHERE sku = $1 FOR UPDATE` inside a transaction, then update.
- **Optimistic version:** update only if the version is unchanged.
- **Serializable isolation:** the database aborts one transaction; retry it.

## Retrying serialization failures

```rust
pub fn is_retryable(err: &sqlx::Error) -> bool {
    match err {
        sqlx::Error::Database(db) => matches!(db.code().as_deref(), Some("40001") | Some("40P01")),
        _ => false,
    }
}
```

Retry rules:

- Retry the **entire** transaction, including reads, because earlier reads may be stale.
- Bound the attempts and add backoff with jitter.
- Make sure side effects outside the database are not repeated by a retry, or perform them after commit.

## Repository boundary

```rust
pub struct Account {
    pub id: i64,
    pub balance: i64,
}

pub trait AccountRepository {
    fn load(&self, id: i64) -> impl std::future::Future<Output = Result<Option<Account>, String>> + Send;
    fn save(&self, account: &Account) -> impl std::future::Future<Output = Result<(), String>> + Send;
}

pub fn apply_fee(account: Account, fee: i64) -> Result<Account, &'static str> {
    if account.balance < fee {
        return Err("insufficient funds");
    }
    Ok(Account { balance: account.balance - fee, ..account })
}
```

`apply_fee` is pure and unit-testable. The service layer coordinates loading, calling domain logic, and saving, using a transaction when multiple writes must be atomic. If the operation must be safe under concurrency, the repository method should perform the version check or lock as part of the write.
