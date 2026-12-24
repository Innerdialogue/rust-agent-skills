---
name: rust-flaky-test-elimination
description: Diagnose and permanently eliminate flaky, non-deterministic Rust tests — fix shared global/static state, process-wide env var races, hardcoded TCP ports, temp-directory collisions, wall-clock timing assumptions, and HashMap iteration-order dependencies. Use when a test passes alone but fails under parallel cargo test, fails intermittently in CI, or passes only with --test-threads=1.
---

# Rust Flaky Test Elimination

A flaky test erodes trust in the entire suite. Never "fix" a flaky test by adding retries, extending `sleep` durations, or forcing `--test-threads=1` globally — find the shared resource or non-deterministic assumption and isolate it permanently.

## When to Use (and When Not To)

**Use when:**
- A test passes when run individually (`cargo test my_test`) but fails when run with the full suite (`cargo test`).
- A test fails intermittently in CI, under load, or on a different OS/CPU count.
- You are auditing tests that touch env vars, filesystems, ports, clocks, `static`/`OnceLock` state, or unordered collections.

**Do not use when:**
- The failure is 100% deterministic (reproduces on every single run) — that is a regular bug or broken test, not flakiness.

## Core Rules

1. **Reproduce flakiness systematically before editing.** Run the suspect test in a tight loop under parallelism (e.g., `cargo nextest run --stress-count 100` or a bash loop with `--test-threads=8`). Use `--test-threads=1` strictly as a *diagnostic signal* (if it passes at 1 thread and fails at 8, you have shared mutable state), never as the final fix.
2. **Eliminate shared process-wide state.**
   - **Env vars:** Do not call `std::env::set_var` (which is `unsafe` in Rust 2024!) in parallel unit tests. Pass config structs or `HashMap<String, String>` directly to functions under test. If you must test real env reading, isolate it in a dedicated integration test binary or spawn a child process with `Command::new(...).env(...)`.
   - **Global statics / registries / CWD:** Pass state as parameters instead of mutating `static Mutex<...>` or `std::env::set_current_dir`.
3. **Never hardcode TCP/UDP ports.** Always bind to `127.0.0.1:0` and read `listener.local_addr().unwrap()` so the OS assigns a free ephemeral port per test.
4. **Never share hardcoded temp paths.** Replace `/tmp/my_test.db` with `tempfile::TempDir::new()` (or `tempfile::NamedTempFile::new()`) so every test gets a unique directory that cleans up on drop.
5. **Remove wall-clock races and `sleep` synchronization.** Replace `thread::sleep` / `tokio::time::sleep` waits with channels, `Barrier`, `Condvar`, `Notify`, or virtual time (`tokio::time::pause()`).
6. **Never assert on `HashMap` / `HashSet` iteration order.** Rust randomizes `HashMap` seeds per instance. Sort outputs before asserting, compare sets directly (`assert_eq!(got_set, expected_set)`), or use `BTreeMap`/`BTreeSet` when deterministic ordering is part of the contract.

## Before / After

### Bad: hardcoded port + shared temp path + env var mutation + `sleep`

```rust
#[test]
fn bad_server_test() {
    std::env::set_var("APP_DATA_DIR", "/tmp/app_test_data");
    let handle = std::thread::spawn(|| start_server("127.0.0.1:8080"));
    std::thread::sleep(std::time::Duration::from_millis(100));
    let body = http_get("http://127.0.0.1:8080/health").unwrap();
    assert_eq!(body, "ok");
    drop(handle);
}
```

### Good: isolated `TempDir`, ephemeral port `0`, injected config, channel handshake

```rust
use std::net::TcpListener;
use std::sync::mpsc;

#[test]
fn server_health_endpoint_responds_ok() {
    let dir = tempfile::tempdir().unwrap();
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();

    let (ready_tx, ready_rx) = mpsc::channel();
    let cfg = AppConfig { data_dir: dir.path().to_path_buf() };

    let handle = std::thread::spawn(move || {
        ready_tx.send(()).unwrap();
        serve_one(listener, cfg)
    });

    ready_rx.recv().unwrap();
    let body = http_get(&format!("http://{addr}/health")).unwrap();
    assert_eq!(body, "ok");
    handle.join().unwrap().unwrap();
}
```

## Common Anti-Patterns

- **Fixing flakiness by sleeping longer.** Turning `sleep(50ms)` into `sleep(500ms)` slows the suite 10x and still fails when CI stalls for 600ms.
- **Globally setting `RUST_TEST_THREADS=1`.** Hides real concurrency bugs and drags down test execution speed across the whole crate.
- **Ignoring `HashMap` randomness until CI hits an unlucky seed.** Comparing `format!("{map:?}")` or `map.keys().collect::<Vec<_>>()` against a fixed `vec!["a", "b"]` will flake randomly.
- **Adding `#[ignore]` to a flaky test and walking away.** An ignored test is a deleted test with extra steps.
- **Mutating `std::env::set_current_dir` in unit tests.** Current working directory is process-global; two tests running on different threads will corrupt each other's relative paths.

## Stop Rules

- **Stop and verify with stress runs** after every flakiness fix — run the fixed test at least 50–100 times in parallel before declaring the flake eliminated.
- **Stop and refactor production code to accept injected config/clock/paths** if a test "must" mutate global env vars, CWD, or singletons — testability friction is a design signal.
- **Stop and check for real concurrency bugs** if stress-testing surfaces a panic or assertion failure even after test isolation — you may have uncovered a genuine production race condition.

## References

- [references/flakiness-root-causes.md](references/flakiness-root-causes.md) — Diagnostic table of the 7 most common Rust test flakiness sources and exact drop-in replacements.
- [references/reproduction-and-ci-hygiene.md](references/reproduction-and-ci-hygiene.md) — Stress-testing commands (`cargo nextest --stress-count`, `--test-threads`), process isolation for env/CWD tests, and CI hygiene.
