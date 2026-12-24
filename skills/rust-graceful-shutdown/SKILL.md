---
name: rust-graceful-shutdown
description: Use this when implementing graceful shutdown in Rust async services—handling SIGINT/SIGTERM, propagating CancellationToken or watch signals, draining in-flight requests and tasks with bounded timeouts, and ordering channel closure, flushes, and runtime drop cleanly.
---

# Rust Graceful Shutdown

A clean shutdown stops accepting new work first, lets in-flight work finish up to a hard deadline, flushes buffered state, and then exits predictably. Never rely on abrupt process exit or `Drop` to finish async work.

## When to Use (and When Not To)

- **Use this skill** when wiring OS signal handling (`ctrl_c` / `SIGTERM`), propagating shutdown to workers via `CancellationToken` or `watch`, draining HTTP/gRPC/background tasks with a bounded timeout, or fixing hung exits and lost telemetry/writes on shutdown.
- **Do not use this skill** for:
  - Per-branch `tokio::select!` data-loss bugs (use `rust-async-cancellation-safety`).
  - General task spawning and `JoinSet` basics (use `rust-tokio-runtime-and-tasks`).
  - Choosing channel types for normal message flow (use `rust-channels-and-backpressure`).

## Core Rules

1. **Follow the four-stage shutdown sequence:**
   - **Stage 1 — Stop ingress:** catch `SIGINT`/`SIGTERM` and stop accepting new connections, RPCs, or queue items.
   - **Stage 2 — Signal & drain:** trigger a `CancellationToken` (or `watch::Sender<bool>`), close input channels, and await in-flight tasks via `TaskTracker` or `JoinSet`.
   - **Stage 3 — Bound the drain:** wrap the drain phase in `tokio::time::timeout` so a wedged peer cannot block deployment rollouts forever; abort stragglers after the deadline.
   - **Stage 4 — Flush & drop in order:** flush DB pools, log/trace exporters, and buffered writers **after** workers exit and **before** dropping the Tokio runtime. See [references/flush-and-drop-order.md](references/flush-and-drop-order.md).
2. **Handle both `ctrl_c` and `SIGTERM` on Unix.** Containers and orchestrators (Docker, Kubernetes, systemd) send `SIGTERM`, not `SIGINT`. Gate `tokio::signal::unix` behind `#[cfg(unix)]`.
3. **Never rely on `Drop` for async cleanup.** `Drop::drop` is synchronous and cannot `.await`; expose explicit `async fn shutdown(self)` methods on components that must flush over I/O.
4. **Separate "stop accepting new work" from "hard cancel".** Use a two-phase token (or parent/child `CancellationToken`) when workers need a grace window to finish their current request before forced cancellation.

## Concrete Before / After Patterns

### Handling `SIGINT` + `SIGTERM` and Draining with a Bounded Timeout

**Before (ignores `SIGTERM`, drops in-flight background tasks on exit):**
```rust
#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    tokio::spawn(run_worker());
    tokio::signal::ctrl_c().await?;
    Ok(()) // Worker is abruptly cancelled mid-write!
}
```

**After (cross-platform signal helper + `CancellationToken` + bounded drain):**
```rust
use std::time::Duration;
use tokio::task::JoinSet;
use tokio_util::sync::CancellationToken;

async fn shutdown_signal() {
    let ctrl_c = async {
        let _ = tokio::signal::ctrl_c().await;
    };

    #[cfg(unix)]
    let terminate = async {
        if let Ok(mut sig) =
            tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())
        {
            sig.recv().await;
        }
    };

    #[cfg(not(unix))]
    let terminate = std::future::pending::<()>();

    tokio::select! {
        _ = ctrl_c => {},
        _ = terminate => {},
    }
}

async fn run_service() {
    let shutdown = CancellationToken::new();
    let mut tasks = JoinSet::new();
    tasks.spawn(run_worker(shutdown.child_token()));

    shutdown_signal().await;
    shutdown.cancel();

    let drain = async {
        while let Some(res) = tasks.join_next().await {
            if let Err(err) = res {
                eprintln!("worker join error: {err}");
            }
        }
    };

    if tokio::time::timeout(Duration::from_secs(10), drain).await.is_err() {
        eprintln!("drain timed out; aborting remaining tasks");
        tasks.abort_all();
        while tasks.join_next().await.is_some() {}
    }
}
```

## Anti-Patterns & Stop Rules

- **Calling `std::process::exit(0)` inside a signal handler**—skips destructors, skips flushes, and corrupts buffered files/telemetry.
- **Waiting forever for tasks to drain without a timeout**—causes container orchestrators to send `SIGKILL` mid-flush.
- **Closing the runtime (`rt.shutdown_background()`) while assuming `spawn_blocking` tasks finished**—blocking tasks cannot be preemptively cancelled; bound them with `shutdown_timeout`.
- **Leaving a `Sender` clone alive during shutdown** so channel-driven workers never observe `None` and hang until the drain timeout expires.
- **Verification & Budget Mode:** Test shutdown paths deterministically using a manual `CancellationToken` (without sending real OS signals) and `#[tokio::test(flavor = "current_thread", start_paused = true)]` to verify both normal drain and timeout-abort paths. Report checks honestly as `Passed`, `Failed`, or `Not run`.

## References

- [references/shutdown-signals-and-draining.md](references/shutdown-signals-and-draining.md) — Comparing `CancellationToken`, `watch`, and `broadcast`, plus `TaskTracker` and `JoinSet` drain patterns.
- [references/flush-and-drop-order.md](references/flush-and-drop-order.md) — Component shutdown ordering, telemetry/DB flushing, and handling `spawn_blocking` stragglers.
