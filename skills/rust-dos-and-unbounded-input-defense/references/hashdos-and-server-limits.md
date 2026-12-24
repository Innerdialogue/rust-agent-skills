# HashDoS and Server Limits

## HashDoS

Hash flooding sends many keys that collide in a hash table, degrading lookups from O(1) towards O(n) and burning CPU.

| Hasher | Keyed / randomized | Use with attacker-controlled keys? |
|---|---|---|
| `std::collections::hash_map::RandomState` (default `HashMap`) | Yes, random keys per process | Yes |
| `ahash` with default random seeds | Yes by default | Generally yes; verify seeds are random |
| `ahash` / `gxhash` with fixed seeds | No | No |
| `rustc-hash` (`FxHash`) | No | No |
| Custom trivial hashers | No | No |

Rules:

1. Keep the default `HashMap`/`HashSet` for maps keyed by request data, unless profiling shows hashing is a real bottleneck.
2. If a faster hasher is needed, use one with random keys and confirm that behaviour in its documentation and version.
3. Fast unkeyed hashers are fine for trusted keys: interned IDs, compiler internals, small fixed sets.
4. Bound the number of entries per map built from a request, regardless of hasher.
5. Remember `HashMap` iteration order depends on random keys; never rely on it.

```rust
use std::collections::HashMap;

// Attacker-controlled header names: default randomized hasher is appropriate.
fn count_headers<'a>(names: impl Iterator<Item = &'a str>) -> HashMap<&'a str, usize> {
    let mut counts = HashMap::new();
    for n in names {
        *counts.entry(n).or_insert(0) += 1;
    }
    counts
}
```

## Server resource limits

| Resource | Limit to set | Notes |
|---|---|---|
| Request body | Maximum bytes | Enforce on decoded body too if compressed |
| Headers | Maximum count and total bytes | Also cap individual header length |
| URI / request line | Maximum length | |
| Connections | Maximum concurrent, per-IP caps | Use accept backpressure |
| Header read time | Timeout | Defeats slow-header clients |
| Body read time | Timeout or minimum throughput | Defeats slow-body clients |
| Idle keep-alive | Timeout | Frees held connections |
| Whole request | Timeout | Includes handler time |
| In-flight requests | Concurrency limit | Queue boundedly, reject with 503 when full |
| WebSocket messages | Maximum frame/message size | |

Framework configuration differs; check the server's defaults rather than assuming limits exist. Place limits in the outermost layer possible, and keep application-level limits as defence in depth.

## Tokio-style timeout sketch

```rust
use std::time::Duration;

async fn with_request_timeout<F, T>(fut: F) -> Result<T, &'static str>
where
    F: std::future::Future<Output = T>,
{
    tokio::time::timeout(Duration::from_secs(30), fut)
        .await
        .map_err(|_| "request timed out")
}
```

Cancelling a future drops it; make sure dropped handlers release resources and do not leave partial writes in shared state.

## Testing resource limits

- Send declared lengths of `0`, the limit, limit + 1, and the maximum integer value.
- Send compressed data that expands past the limit.
- Send deeply nested JSON/structures at limit and limit + 1.
- Open connections and send headers one byte at a time to verify timeouts.
- Assert memory stays bounded (for example with an allocation-tracking allocator) while processing hostile inputs.
