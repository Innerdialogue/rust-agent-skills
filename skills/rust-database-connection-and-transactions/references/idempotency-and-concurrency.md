# Idempotency and Concurrency

## Idempotency keys

Clients and queues retry. A write that is not idempotent can be applied twice: duplicate charges, duplicate orders, duplicate emails.

Pattern:

1. The client sends a unique idempotency key per logical operation.
2. The server stores the key with a `UNIQUE` constraint in the same transaction as the write.
3. If the insert conflicts, the operation already happened; return the stored result.

```sql
CREATE TABLE idempotency_keys (
    key           TEXT PRIMARY KEY,
    request_hash  TEXT NOT NULL,
    response_body TEXT,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
```

```rust
use sqlx::PgPool;

#[derive(Debug, PartialEq, Eq)]
pub enum Claim {
    New,
    Duplicate { same_request: bool },
}

pub async fn claim_key(pool: &PgPool, key: &str, request_hash: &str) -> Result<Claim, sqlx::Error> {
    let inserted = sqlx::query(
        "INSERT INTO idempotency_keys (key, request_hash) VALUES ($1, $2) ON CONFLICT (key) DO NOTHING",
    )
    .bind(key)
    .bind(request_hash)
    .execute(pool)
    .await?
    .rows_affected();

    if inserted == 1 {
        return Ok(Claim::New);
    }
    let existing: String = sqlx::query_scalar("SELECT request_hash FROM idempotency_keys WHERE key = $1")
        .bind(key)
        .fetch_one(pool)
        .await?;
    Ok(Claim::Duplicate { same_request: existing == request_hash })
}
```

In production, claim the key and perform the write in the **same transaction**, and store the response so duplicates can return it. Reject a duplicate key whose request hash differs.

Avoid "check then insert" without a unique constraint: two concurrent requests can both see no row and both insert.

## Optimistic vs pessimistic concurrency

| Approach | Mechanism | Best when | Cost |
|---|---|---|---|
| Optimistic | Version column or compare old values in `WHERE` | Conflicts are rare; user edits | Caller must handle conflicts |
| Pessimistic | `SELECT ... FOR UPDATE` inside a transaction | Conflicts are frequent; short critical sections | Locks block other writers; deadlock risk |
| Atomic statement | Single `UPDATE` with conditions or expressions | Simple counters, balances, stock | Limited to logic expressible in SQL |

Optimistic update with affected-row check:

```rust
use sqlx::PgPool;

pub async fn set_state(pool: &PgPool, id: i64, from: &str, to: &str) -> Result<bool, sqlx::Error> {
    let rows = sqlx::query("UPDATE jobs SET state = $1 WHERE id = $2 AND state = $3")
        .bind(to)
        .bind(id)
        .bind(from)
        .execute(pool)
        .await?
        .rows_affected();
    Ok(rows == 1)
}
```

Comparing the expected previous state works like a version check for workflow transitions.

Pessimistic lock inside a transaction:

```rust
use sqlx::PgPool;

pub async fn locked_balance(pool: &PgPool, id: i64) -> Result<i64, sqlx::Error> {
    let mut tx = pool.begin().await?;
    let balance: i64 = sqlx::query_scalar("SELECT balance FROM accounts WHERE id = $1 FOR UPDATE")
        .bind(id)
        .fetch_one(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(balance)
}
```

The lock is released when the transaction ends, so the update must happen in the same transaction. Lock rows in a consistent order across code paths to reduce deadlocks.

## Eliminating N+1 queries

Symptoms: query logs show one query per row; latency grows linearly with result size.

Fixes:

- **Join** parent and child rows in one query and group in Rust.
- **Batched lookup:** collect IDs, then `WHERE parent_id = ANY($1)`.
- **Aggregation in SQL:** `GROUP BY` for counts and sums.

```rust
use std::collections::HashMap;
use sqlx::PgPool;

pub async fn tags_by_post(pool: &PgPool, post_ids: &[i64]) -> Result<HashMap<i64, Vec<String>>, sqlx::Error> {
    let rows: Vec<(i64, String)> = sqlx::query_as(
        "SELECT post_id, tag FROM post_tags WHERE post_id = ANY($1) ORDER BY post_id, tag",
    )
    .bind(post_ids)
    .fetch_all(pool)
    .await?;

    let mut map: HashMap<i64, Vec<String>> = HashMap::new();
    for (post_id, tag) in rows {
        map.entry(post_id).or_default().push(tag);
    }
    Ok(map)
}
```

Batch large ID lists in chunks if the database or driver limits parameter sizes.

## Testing concurrency and idempotency

- Run two concurrent updates against the same row and assert exactly one succeeds or that the final value reflects both changes.
- Send the same request twice with one idempotency key and assert a single row and identical responses.
- Force a failure midway through a transaction and assert no partial writes remain.
- Count queries in integration tests (for example via database statistics or query logging) to catch N+1 regressions.
