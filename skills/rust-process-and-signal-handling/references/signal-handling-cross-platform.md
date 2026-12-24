# Cross-Platform Signal Handling

## Synchronous Binaries (`ctrlc` crate)

Use an `Arc<AtomicBool>` checked at loop boundaries so cleanup code runs normally and `Drop` destructors execute:

```rust
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

pub fn install_shutdown_flag() -> Result<Arc<AtomicBool>, ctrlc::Error> {
    let running = Arc::new(AtomicBool::new(true));
    let r = Arc::clone(&running);
    ctrlc::set_handler(move || {
        r.store(false, Ordering::SeqCst);
    })?;
    Ok(running)
}
```

Enable the `termination` feature on `ctrlc` (`ctrlc = { version = "3", features = ["termination"] }`) so Unix `SIGTERM` and `SIGHUP` also trigger the handler.

## Async Binaries (`tokio::signal`)

```rust
pub async fn shutdown_signal() {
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
```

## Platform Differences

| Signal / Event | Unix (Linux/macOS) | Windows |
| --- | --- | --- |
| Interactive interrupt | `SIGINT` (`Ctrl+C`) | `CTRL_C_EVENT` |
| Container / service stop | `SIGTERM` | `CTRL_BREAK_EVENT` / service control handler |
| Forced kill (uncatchable) | `SIGKILL` | `TerminateProcess` |
