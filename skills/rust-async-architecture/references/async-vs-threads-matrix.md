# Async vs OS Threads vs Rayon Decision Matrix

| Workload Profile | Best Fit | Why |
| --- | --- | --- |
| High-concurrency network I/O (HTTP/gRPC servers, proxies, WebSockets, many sockets) | **Async (`tokio`)** | Multiplexes thousands of waiting tasks onto a small OS thread pool with low per-task memory overhead. |
| Low-concurrency I/O, simple CLIs, blocking C FFI, or heavy local file I/O | **OS threads (`std::thread`)** | Simpler control flow, zero executor overhead, native backtraces, no `Send` future or pinning friction. |
| CPU-bound data parallelism (parsing batches, image/math/compression transforms) | **`rayon`** | Work-stealing thread pool sized to CPU cores; avoids starving an async I/O executor. |
| Mixed I/O service with occasional heavy CPU work | **Async shell + `rayon` / `spawn_blocking`** | Keeps network latency low while offloading compute to dedicated CPU threads. |

## The Sans-IO / Sync-Core Pattern

Structure protocol handlers and workflows as two layers:

1. **Sync Core (Pure State Machine)**
   - Inputs: decoded bytes, parsed events, timestamps passed as values (`Instant` or domain time).
   - Outputs: next state, domain commands/effects (`enum Effect { SendFrame(Bytes), SetTimer(Duration), Emit(Event) }`).
   - Benefits: deterministic unit tests, fuzzing-friendly, zero runtime dependency, reusable across sync and async callers.

2. **Async Shell (Imperative Driver)**
   - Owns sockets, channels, timers, and runtime handles.
   - Feeds I/O results into the sync core and executes returned effects.
   - Handles cancellation, backpressure, and graceful shutdown.

## Quick Litmus Test for `async fn`

Ask before writing `async fn foo(...)`:
- Does `foo` directly `.await` an I/O operation, timer, or async channel?
- If **no**, make `foo` a synchronous `fn`. Callers inside `async` blocks can call synchronous functions directly with zero overhead (provided they do not block for long).
