---
name: rust-caching-and-memoization
description: Add in-memory caching and memoization to Rust programs without unbounded memory growth - use bounded caches with capacity, LRU-style eviction, and TTL or TTI expiry (for example moka), replace ever-growing HashMap caches in long-running services, coalesce concurrent misses for the same key to prevent cache stampedes, and invalidate entries explicitly when underlying data changes. Use when adding a cache or memoization layer, when memory grows over time in a service, when a popular key expiring causes a burst of identical backend loads, or when cached data goes stale after writes.
---

# Rust Caching and Memoization

## Overview

A cache trades memory and freshness for speed. The most common production failure is a cache that never evicts: a `HashMap` keyed by user, URL, or request parameters grows with every distinct key until the process runs out of memory. The next most common failures are stampedes, where many concurrent requests miss the same key and all recompute it, and staleness, where writes do not invalidate cached reads.

**Core principle:** every cache needs a bound (capacity, weight, or expiry), a plan for concurrent misses, and a plan for invalidation. Measure hit rate and size rather than assuming caching helps.

## When to Use

- Adding a cache in front of a database, remote API, or expensive computation.
- Memoizing pure function results.
- Memory growth in a long-running service that correlates with distinct keys seen.
- Latency spikes or backend overload when popular cache entries expire.
- Stale responses after updates.

**When NOT to use:** data that is cheap to compute, rarely reused, or must always be fresh. Do not add a cache before measuring that the underlying work is a bottleneck.

## Rules

1. **Bound every cache.** Set a maximum capacity or weight, and usually a time-to-live (TTL) or time-to-idle (TTI). Never use a plain `HashMap` as a cache in a long-running process unless its key space is small and fixed.
2. **Prefer a maintained concurrent cache** such as `moka` for shared caches; it provides capacity limits, eviction, expiry, and concurrent miss coalescing.
3. **Key caches by everything that affects the result**, including tenant, locale, permissions, and relevant parameters, so entries are never served to the wrong context.
4. **Coalesce concurrent misses for the same key** (single-flight), for example with `moka`'s `get_with` or `try_get_with`.
5. **Do not cache errors** unless deliberately negative-caching with a short TTL.
6. **Invalidate explicitly on writes** for data that must not be stale; use TTL as a backstop, not the only mechanism, when staleness matters.
7. **Consider values wrapped in `Arc`** when cached values are large, because `get` returns a clone of the value.
8. **Do not hold a lock while computing a cached value** in a hand-rolled cache; compute outside the lock or use single-flight support.
9. **Cache pure results only.** If the computation depends on time, user identity, or mutable global state, include those inputs in the key or do not cache.

## Unbounded vs bounded

Before (grows forever):

```rust
use std::collections::HashMap;
use std::sync::Mutex;

pub struct Profiles {
    cache: Mutex<HashMap<u64, String>>,
}

impl Profiles {
    pub fn insert(&self, user_id: u64, profile: String) {
        self.cache.lock().unwrap().insert(user_id, profile);
        // Nothing is ever removed.
    }
}
```

After (bounded, expiring):

```rust
use std::time::Duration;
use moka::sync::Cache;

pub struct Profiles {
    cache: Cache<u64, String>,
}

impl Profiles {
    pub fn new() -> Self {
        let cache = Cache::builder()
            .max_capacity(10_000)
            .time_to_live(Duration::from_secs(300))
            .time_to_idle(Duration::from_secs(60))
            .build();
        Profiles { cache }
    }

    pub fn get(&self, user_id: u64) -> Option<String> {
        self.cache.get(&user_id)
    }

    pub fn insert(&self, user_id: u64, profile: String) {
        self.cache.insert(user_id, profile);
    }
}
```

`moka::sync::Cache` is cheap to clone and share across threads; no extra `Mutex` is needed.

## Stampede protection with single-flight

```rust
use moka::sync::Cache;

pub fn profile_or_load<F>(cache: &Cache<u64, String>, user_id: u64, load: F) -> Result<String, std::sync::Arc<String>>
where
    F: FnOnce() -> Result<String, String>,
{
    // Concurrent callers for the same missing key wait for one load.
    cache.try_get_with(user_id, load)
}
```

In async code use `moka::future::Cache`, whose `try_get_with` takes a future and coalesces concurrent misses the same way.

## Explicit invalidation

```rust
use moka::sync::Cache;

pub fn update_profile(cache: &Cache<u64, String>, user_id: u64, save: impl FnOnce(u64)) {
    save(user_id);            // write to the source of truth first
    cache.invalidate(&user_id); // then drop the stale entry
}
```

Invalidate after the write succeeds, so a failed write does not evict a still-correct entry. Concurrent readers can still repopulate the cache with old data between the write and invalidation; see the references for mitigations.

## Simple memoization

For pure functions with a small, bounded set of inputs in a single-threaded context, a local map is fine:

```rust
use std::collections::HashMap;

pub struct Fib {
    memo: HashMap<u64, u64>,
}

impl Fib {
    pub fn new() -> Self {
        Fib { memo: HashMap::new() }
    }

    pub fn get(&mut self, n: u64) -> u64 {
        if n < 2 {
            return n;
        }
        if let Some(&v) = self.memo.get(&n) {
            return v;
        }
        let v = self.get(n - 1) + self.get(n - 2);
        self.memo.insert(n, v);
        v
    }
}
```

If the memo lives for the life of a service and inputs are unbounded, it is a cache and needs a bound.

More: [references/bounded-caches.md](references/bounded-caches.md) and [references/stampedes-and-invalidation.md](references/stampedes-and-invalidation.md).

## Choosing an approach

| Situation | Approach |
|---|---|
| Pure function, small fixed input set, single owner | `HashMap` memo local to the computation |
| Shared cache in a service | Bounded concurrent cache (`moka`) with capacity and TTL/TTI |
| Expensive async loads with concurrent requests | `moka::future::Cache::try_get_with` or another single-flight mechanism |
| Values vary widely in size | Weight-based capacity (`weigher` + `max_capacity`) |
| Must reflect writes immediately | Explicit invalidation on write, plus TTL backstop |
| Shared across processes or hosts | An external cache; plan invalidation across instances |

## Anti-patterns

- `static` or long-lived `HashMap`/`Mutex<HashMap<_, _>>` caches that only insert.
- TTL without a capacity limit when the key space is large (expired entries still occupy memory until evicted).
- Caching per request instead of sharing one cache.
- Keys that omit tenant, locale, or authorization context.
- Caching `Result::Err` values for the full TTL.
- Holding a `Mutex` or `RwLock` guard while loading from the database or network.
- Updating the cache before the source of truth, or forgetting invalidation on delete.
- Asserting cache behaviour with wall-clock sleeps in tests.

## Stop Rules

- Stop and ask before caching authorization decisions, personal data, or secrets; confirm isolation, expiry, and clearing requirements.
- If cached data must be consistent across multiple instances, confirm the invalidation strategy (pub/sub, versioned keys, short TTL) before implementing.
- If adding a caching dependency, confirm it is acceptable for the project and check its maintenance status.

## Verification Checklist

- [ ] Every long-lived cache has a capacity or weight bound, and expiry where appropriate
- [ ] Cache keys include all inputs that change the result, including tenant and permission context
- [ ] Concurrent misses for one key trigger a single load
- [ ] Errors are not cached unintentionally
- [ ] Writes and deletes invalidate affected entries after the write succeeds
- [ ] No lock is held across the load operation in hand-rolled caches
- [ ] Tests cover eviction or bounds, expiry (with controllable time where supported), concurrent misses, and invalidation
- [ ] `cargo test` passes

## References

- [references/bounded-caches.md](references/bounded-caches.md): capacity vs weight, TTL vs TTI, moka configuration, a minimal bounded map, and memory-leak diagnosis.
- [references/stampedes-and-invalidation.md](references/stampedes-and-invalidation.md): single-flight loading, error handling, invalidation ordering, races, and testing caches.
