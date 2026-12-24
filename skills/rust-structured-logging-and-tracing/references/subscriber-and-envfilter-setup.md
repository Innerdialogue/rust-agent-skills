# Subscriber and EnvFilter Setup

## Recommended `Cargo.toml` Features

```toml
[dependencies]
tracing = "0.1"
tracing-subscriber = { version = "0.3", features = ["env-filter", "json"] }
# Optional: non-blocking stdout/file writer for high-throughput services
# tracing-appender = "0.2"
```

`tracing-subscriber` automatically bridges the `log` crate (via its default `tracing-log` feature), so dependencies that emit `log::warn!` appear in your `tracing` output without extra setup.

## Production-Ready `init_tracing` with Non-Blocking Writer

If stdout/stderr can block under container log-driver backpressure, wrap it with `tracing_appender::non_blocking` and **return the `WorkerGuard` to `main()`** so it is dropped only after the server shuts down.

```rust
use tracing_appender::non_blocking::WorkerGuard;
use tracing_subscriber::{EnvFilter, fmt, layer::SubscriberExt, util::SubscriberInitExt};

pub enum LogFormat {
    Json,
    Pretty,
}

pub fn init_tracing(format: LogFormat) -> WorkerGuard {
    let filter = EnvFilter::try_from_default_env().unwrap_or_else(|_| {
        // Safe default: info globally, debug for this crate, warn for chatty deps.
        EnvFilter::new("info,my_service=debug,hyper=warn,h2=warn,sqlx::query=warn")
    });

    let (non_blocking, guard) = tracing_appender::non_blocking(std::io::stdout());

    let registry = tracing_subscriber::registry().with(filter);
    match format {
        LogFormat::Json => {
            registry
                .with(
                    fmt::layer()
                        .with_writer(non_blocking)
                        .json()
                        .flatten_event(true)
                        .with_current_span(true)
                        .with_span_list(false)
                        .with_target(true),
                )
                .init();
        }
        LogFormat::Pretty => {
            registry
                .with(fmt::layer().with_writer(non_blocking).compact())
                .init();
        }
    }

    guard // Caller MUST bind `let _log_guard = init_tracing(...);` in main()!
}
```

## `EnvFilter` Directive Guidelines

- **Always set a module-scoped default** so production doesn't drown in `hyper`/`h2`/`tower`/`sqlx` debug chatter.
- **Avoid `RUST_LOG=trace` in production:** `h2` and `hyper` emit frame-by-frame logs at `trace` that can include headers and saturate CPU/disk.
- **Filter noisy `sqlx` query dumps:** `sqlx::query=warn` prevents logging full SQL statements on every request while keeping slow-query warnings.
- **Never panic on malformed `RUST_LOG`:** if `try_from_default_env()` fails, fall back to the safe default and log a single warning once initialized.

## Testing with `tracing`

- Use `tracing_subscriber::fmt().with_test_writer().try_init().ok();` in integration tests so logs are captured by `cargo test` and repeated test calls don't panic on double initialization.
