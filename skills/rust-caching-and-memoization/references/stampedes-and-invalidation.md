# Stampedes and Invalidation

## Cache stampede

When a popular entry expires or is evicted, many concurrent requests can miss at the same time and all run the expensive load. This multiplies backend load exactly when the cache was supposed to protect it.

### Single-flight with moka

```rust
use std::sync::Arc;
use moka::future::Cache;

pub async fn get_report(
    cache: &Cache<String, Arc<String>>,
    db_load: impl FnOnce(String) -> std::pin::Pin<Box<dyn std::future::Future<Output = Result<String, String>> + Send>>,
    key: String,
) -> Result<Arc<String>, Arc<String>> {
    cache
        .try_get_with(key.clone(), async move { db_load(key).await.map(Arc::new) })
        .await
}
```

`try_get_with` guarantees that concurrent calls on the same missing key are coalesced into one evaluation of the initializer, and it does not insert a value when the initializer returns `Err`. Other callers receive the same error wrapped in `Arc`.

### Hand-rolled single-flight sketch

If no cache crate is used, a common pattern is a map of per-key locks or shared futures:

1. Look up the value in the cache.
2. On a miss, look up or insert an in-flight entry for the key.
3. The first caller performs the load; others wait on the in-flight entry.
4. Store the result, remove the in-flight entry, and wake waiters.

Make sure in-flight entries are removed even if the loader fails or the leader is cancelled, otherwise later callers wait forever or the map grows.

## Other stampede mitigations

- **Jittered TTLs:** expire entries at slightly different times so many keys do not expire together.
- **Early refresh:** refresh popular entries in the background before they expire.
- **Serve stale while revalidating:** return the old value while one task refreshes it, if staleness is acceptable.

## Invalidation

| Strategy | How | Trade-off |
|---|---|---|
| TTL only | Entries expire automatically | Simple, but stale until expiry |
| Explicit invalidation | Remove keys affected by a write | Fresh sooner; must find all affected keys |
| Versioned keys | Include a version or generation in the key | Old entries become unreachable; needs cleanup by eviction |
| Write-through | Update the cache as part of the write | Can serve fresh data immediately; more complex with concurrency |

### Ordering

Invalidate after the source of truth is updated:

```rust
use moka::sync::Cache;

pub fn rename_user(
    cache: &Cache<u64, String>,
    id: u64,
    new_name: &str,
    save: impl FnOnce(u64, &str) -> Result<(), String>,
) -> Result<(), String> {
    save(id, new_name)?;
    cache.invalidate(&id);
    Ok(())
}
```

### Invalidation race

A reader can load old data before a write commits, then insert it after the invalidation:

1. Reader misses and starts loading old value.
2. Writer updates the database and invalidates the key.
3. Reader inserts the old value into the cache.

Mitigations include versioned keys, short TTLs as a backstop, or re-checking a version after loading. Choose based on how harmful brief staleness is.

### Derived keys

If one write affects many cached entries (for example a list view and several detail views), either invalidate all affected keys, use a shared generation counter in the keys, or accept TTL-based staleness.

## Testing caches

- **Bounds:** insert more distinct keys than the capacity, run pending maintenance, and check the size stays bounded.
- **Expiry:** use the cache's support for custom time sources if available, or very short TTLs with generous margins; avoid tight wall-clock assertions.
- **Single-flight:** run concurrent loads for one key with a loader that increments an atomic counter, then assert the counter is 1.
- **Invalidation:** write, invalidate, and assert the next read observes the new value.
- **Errors:** make the loader fail and assert the error is not stored as a cached value.
