# Flush and Drop Ordering

Shut down subsystems in reverse dependency order so downstream sinks stay alive until upstream producers finish:

1. **Ingress listeners** (HTTP/gRPC/TCP accept loops, queue consumers) stop accepting new work.
2. **In-flight handlers & workers** drain to completion (bounded by timeout) and drop their channel `Sender`s.
3. **Background batchers / aggregators** observe channel closure (`None`), flush final batches, and exit.
4. **External clients & pools** (DB pools, Kafka/Redis producers, OpenTelemetry/tracing exporters) run explicit `async fn flush/shutdown`.
5. **Tokio runtime** exits `block_on` (or calls `rt.shutdown_timeout(Duration::from_secs(5))`).

## `spawn_blocking` Caveat

Tokio cannot forcefully kill an OS thread running a `spawn_blocking` closure. If a blocking task hangs (e.g., stuck DNS or sync socket without timeout):
- Always configure timeouts on blocking I/O and pass an `Arc<AtomicBool>` stop flag into long CPU loops.
- Dropping a `Runtime` waits indefinitely for `spawn_blocking` threads unless you call `rt.shutdown_timeout(duration)`.
