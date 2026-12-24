# Lock & Concurrency Primitive Selection

| Primitive | Hold Across `.await`? | Poisoning? | Best For |
| --- | --- | --- | --- |
| `std::sync::Mutex<T>` | **Never** | Yes | Short, fast in-memory state updates (microseconds) with zero extra deps |
| `parking_lot::Mutex<T>` | **Never** | No | Lower overhead, smaller footprint, optional deadlock detection feature |
| `tokio::sync::Mutex<T>` | Yes (FIFO fair) | No | Protecting an async I/O resource that must be held across `.await` |
| `std::sync::RwLock<T>` / `tokio::sync::RwLock<T>` | Only `tokio` | `std` only | Strongly read-heavy data where reads are non-trivial; beware writer starvation & recursive read deadlocks |
| Actor task + bounded `mpsc` | N/A (owned) | No | Complex stateful workflows, I/O + state combined, natural backpressure |
| `ArcSwap` / `watch` | N/A (lock-free read) | No | Infrequently updated config/snapshots read on hot paths |

## Minimizing Contention Checklist

1. **Extract work out of the lock:** compute hashes, allocate strings, format logs, or parse JSON *before* locking or *after* dropping the guard.
2. **Clone small handles, not large data:** store `Arc<ImmutableData>` inside the mutex so readers lock, clone the `Arc` pointer, and drop the guard immediately.
3. **Avoid nested locks:** if two fields are always updated together, put them in one struct behind one mutex.
