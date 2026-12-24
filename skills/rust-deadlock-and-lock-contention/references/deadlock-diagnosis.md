# Diagnosing Rust & Async Deadlocks

## Fast Triage: Deadlock vs Executor Starvation

- **CPU near 0% and tasks stop progressing:** likely a true deadlock (lock cycle, channel cycle, leaked `Sender`, or `RwLock` self-deadlock).
- **CPU pegged at 100% on worker threads:** likely executor starvation (tight CPU loop, spin-lock, or blocking call inside async).

## Common Rust Deadlock Traps

1. **`std::sync::Mutex` held across `.await`:** Run `cargo clippy --all-targets -- -D clippy::await_holding_lock` to catch these statically.
2. **Same-task `RwLock` re-entrancy:** Task acquires `rw.read().await`, calls helper that also calls `rw.read().await`. If a writer arrived in between, Tokio's write-preferring `RwLock` blocks the second read -> permanent self-deadlock.
3. **`DashMap` shard deadlock:** Holding a `Ref`/`RefMut` from `map.get(&k1)` while calling `map.get_mut(&k2)` (or across `.await`). If `k1` and `k2` hash to the same shard, the task deadlocks itself.
4. **Lock + bounded channel cycle:** Task A holds lock `L` and awaits `tx.send().await`; Task B receives from `rx` only after acquiring lock `L`.

## Diagnostic Tools (Run Only When Available)

- **Clippy lint:** `cargo clippy -- -D clippy::await_holding_lock -D clippy::await_holding_refcell_ref`
- **Timeout guard in tests:** wrap reproducing tests in `tokio::time::timeout(Duration::from_secs(2), ...)`.
- **Tokio runtime inspection:** `tokio-console` (requires `--cfg tokio_unstable` and `console-subscriber`) or Tokio task dumps to see which `.await` point each task is parked on.
- **OS thread stacks:** `gdb` / `lldb` (`thread apply all bt`) or `parking_lot`'s `deadlock_detection` feature for OS-thread mutex cycles.
