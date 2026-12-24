# Bounded Caches

## Bounds to configure

| Bound | Meaning | Use when |
|---|---|---|
| Maximum capacity | Maximum number of entries | Entries have similar size |
| Maximum weight | Maximum total weight computed per entry | Entry sizes vary widely |
| Time to live (TTL) | Entry expires a fixed time after insert or update | Data becomes stale after a known period |
| Time to idle (TTI) | Entry expires if not accessed for a period | Cold entries should be released |

TTL alone does not bound memory if many distinct keys arrive within the TTL window. Combine expiry with a capacity or weight limit.

## moka configuration

```rust
use std::sync::Arc;
use std::time::Duration;
use moka::sync::Cache;

pub type PageCache = Cache<String, Arc<Vec<u8>>>;

pub fn page_cache() -> PageCache {
    Cache::builder()
        .weigher(|_key: &String, value: &Arc<Vec<u8>>| -> u32 {
            value.len().try_into().unwrap_or(u32::MAX)
        })
        .max_capacity(64 * 1024 * 1024) // about 64 MiB of page bytes
        .time_to_live(Duration::from_secs(600))
        .build()
}
```

Storing `Arc<Vec<u8>>` makes the clone returned by `get` cheap.

Eviction and expiry in `moka` are processed lazily during cache operations. `entry_count()` is approximate until pending maintenance runs; call `run_pending_tasks()` before asserting counts in tests.

## Async caches

```rust
use std::time::Duration;
use moka::future::Cache;

pub fn user_cache() -> Cache<u64, String> {
    Cache::builder()
        .max_capacity(50_000)
        .time_to_live(Duration::from_secs(120))
        .build()
}

pub async fn lookup(cache: &Cache<u64, String>, id: u64) -> Option<String> {
    cache.get(&id).await
}
```

Do not call the synchronous `moka::sync::Cache` loader with blocking I/O from async tasks; use the future cache or move blocking work to a blocking thread pool.

## A minimal bounded map

When a dependency is not acceptable and access is single-threaded or already behind a lock, a simple insertion-order bound is enough for small caches. It is not LRU: it evicts the oldest inserted key.

```rust
use std::collections::{HashMap, VecDeque};
use std::hash::Hash;

pub struct FifoCache<K, V> {
    map: HashMap<K, V>,
    order: VecDeque<K>,
    capacity: usize,
}

impl<K: Eq + Hash + Clone, V> FifoCache<K, V> {
    pub fn new(capacity: usize) -> Self {
        assert!(capacity > 0, "capacity must be positive");
        FifoCache { map: HashMap::new(), order: VecDeque::new(), capacity }
    }

    pub fn get(&self, key: &K) -> Option<&V> {
        self.map.get(key)
    }

    pub fn insert(&mut self, key: K, value: V) {
        if let Some(slot) = self.map.get_mut(&key) {
            *slot = value;
            return;
        }
        if self.map.len() >= self.capacity {
            if let Some(oldest) = self.order.pop_front() {
                self.map.remove(&oldest);
            }
        }
        self.order.push_back(key.clone());
        self.map.insert(key, value);
    }

    pub fn len(&self) -> usize {
        self.map.len()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn never_exceeds_capacity() {
        let mut c = FifoCache::new(2);
        c.insert(1, "a");
        c.insert(2, "b");
        c.insert(3, "c");
        assert_eq!(c.len(), 2);
        assert_eq!(c.get(&1), None);
        assert_eq!(c.get(&3), Some(&"c"));
    }
}
```

For real LRU or segmented LRU behaviour under concurrency, prefer a maintained cache crate.

## Diagnosing unbounded growth

- Check whether memory grows with the number of distinct keys, users, or request shapes.
- Search for `HashMap`, `DashMap`, or `Vec` fields that are inserted into but never removed or cleared.
- Look for caches keyed by unbounded inputs such as raw URLs, query strings, or error messages.
- Add metrics for cache size, hit rate, and eviction count.
