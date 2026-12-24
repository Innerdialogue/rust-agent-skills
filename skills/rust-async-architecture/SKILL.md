---
name: rust-async-architecture
description: Use this when deciding between async Rust and OS threads, structuring async/sync boundaries, keeping pure domain and CPU logic free of infectious async, or designing runtime-agnostic Rust crates and clean binary entrypoints.
---

# Rust Async Architecture

Keep `async` at the I/O boundary and keep domain logic synchronous. Async Rust excels at high-concurrency, I/O-bound workloads (thousands of sockets, multiplexed RPCs, timers), not raw CPU compute or simple sequential tools.

## When to Use (and When Not To)

- **Use this skill** when designing a new Rust service or library that may use `async`, auditing why `async` has spread across pure domain modules, choosing between Tokio, OS threads, and `rayon`, or isolating runtime coupling at crate boundaries.
- **Do not use this skill** for:
  - Spawning tasks, `JoinSet`, or tuning Tokio runtime flavors (use `rust-tokio-runtime-and-tasks`).
  - Moving blocking calls off an existing Tokio executor (use `rust-blocking-in-async`).
  - Data-parallel CPU loops (use `rust-rayon-data-parallelism`).
  - General module/workspace boundary redesign unrelated to async (use `rust-codebase-architecture`).

## Core Rules

1. **Choose the right concurrency model first.** Use OS threads for modest concurrency or blocking syscalls, `rayon` for CPU-bound data parallelism, and `async` when managing many concurrent I/O operations or multiplexed streams. See [references/async-vs-threads-matrix.md](references/async-vs-threads-matrix.md).
2. **Apply the sync-core, async-shell (sans-IO) split.** Keep parsing, validation, state transitions, protocol encoding, and business rules as plain synchronous functions. Let the thin async shell perform reads, writes, timers, and retries.
3. **Stop infectious `async`.** Never mark a function `async fn` unless it directly awaits I/O, timers, or async synchronization—or must satisfy an async trait boundary.
4. **Own the runtime only at the application entrypoint.** Libraries should accept runtime-agnostic traits or take data produced by callers rather than spawning hidden global runtimes. See [references/runtime-boundaries.md](references/runtime-boundaries.md).
5. **Isolate `Send` and lifetime bounds at the boundary.** Borrowed data works cleanly inside synchronous core functions; convert to owned types only when crossing into spawned async tasks.

## Concrete Before / After Patterns

### Separating Domain Logic from Async I/O

**Before (infectious `async` mixed with pure rules):**
```rust
async fn apply_discount(
    db: &DbPool,
    user_id: UserId,
    subtotal_cents: u64,
) -> Result<u64, AppError> {
    let tier = db.fetch_tier(user_id).await?;
    let pct = match tier {
        Tier::Standard => 0,
        Tier::Pro => 10,
        Tier::Enterprise => 20,
    };
    Ok(subtotal_cents - (subtotal_cents * pct / 100))
}
```

**After (pure sync core + thin async shell):**
```rust
fn discount_cents(tier: Tier, subtotal_cents: u64) -> u64 {
    let pct = match tier {
        Tier::Standard => 0,
        Tier::Pro => 10,
        Tier::Enterprise => 20,
    };
    subtotal_cents.saturating_sub(subtotal_cents * pct / 100)
}

async fn apply_discount(
    db: &DbPool,
    user_id: UserId,
    subtotal_cents: u64,
) -> Result<u64, AppError> {
    let tier = db.fetch_tier(user_id).await?;
    Ok(discount_cents(tier, subtotal_cents))
}
```
The pure rule is now trivially unit-testable without a Tokio runtime, mock database, or async test harness.

### Keeping Libraries Free of Hidden Runtimes

**Before (library creates its own Tokio runtime internally):**
```rust
pub fn fetch_config_blocking(url: &str) -> Result<Config, Error> {
    let rt = tokio::runtime::Runtime::new()?;
    rt.block_on(fetch_config_async(url))
}
```

**After (expose async API or accept a caller-owned handle; leave runtime creation to `main`):**
```rust
pub async fn fetch_config(client: &HttpClient, url: &str) -> Result<Config, Error> {
    client.get_json(url).await
}
```
Creating a runtime inside a library panics if called from an existing Tokio runtime and wastes OS threads.

## Anti-Patterns & Stop Rules

- **Defaulting to `async` for CLIs or batch tools** that process a handful of local files sequentially—OS threads or synchronous I/O are simpler, faster to compile, and easier to debug.
- **Wrapping pure state machines in `Arc<Mutex<...>>` and `async fn`** when the state machine never performs I/O.
- **Calling `Runtime::new().block_on(...)` inside a library function** or hot loop.
- **Leaking Tokio-specific types** into a crate's public domain model when plain types or standard traits suffice.
- **Verification & Budget Mode:** When refactoring async boundaries, start with targeted `cargo test -p <crate>` checks before full workspace builds. Always report checks honestly as `Passed`, `Failed`, or `Not run`. For pasted code without workspace access, give architectural recommendations and mark Cargo checks `Not run`.

## References

- [references/async-vs-threads-matrix.md](references/async-vs-threads-matrix.md) — Decision matrix comparing OS threads, async runtimes, and `rayon`, plus sans-IO design patterns.
- [references/runtime-boundaries.md](references/runtime-boundaries.md) — Structuring crate boundaries, avoiding hidden runtimes, and isolating `async` traits.
