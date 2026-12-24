# 7 Root Causes of Flaky Rust Tests (and Exact Fixes)

| Symptom | Root Cause | Permanent Fix |
|---|---|---|
| `AddrInUse` when tests run in parallel | Hardcoded TCP/UDP port (e.g., `:8080`) | Bind to `127.0.0.1:0` and read `listener.local_addr().unwrap()` |
| `NotFound` / `AlreadyExists` / corrupted file | Shared path in `/tmp` or repo fixture mutated in-place | Use `tempfile::TempDir::new()` / `NamedTempFile::new()` per test |
| Random config / wrong env value under parallel runs | `std::env::set_var` / `remove_var` (also `unsafe` in Rust 2024) | Inject config struct/map; or test CLI env via `Command::new(...).env(...)` |
| Relative paths randomly break | `std::env::set_current_dir` in a test | Pass explicit `&Path` to functions, or set `.current_dir(tmp.path())` on a child `Command` |
| Passes locally, times out or races in CI | `thread::sleep` / `tokio::time::sleep` used for synchronization | Use channels (`mpsc`/`oneshot`), `Barrier`, `Notify`, or `#[tokio::test(start_paused = true)]` |
| Fails ~1 in N runs with same elements in different order | Asserting ordered equality on `HashMap` / `HashSet` output | Sort before comparing, compare as `HashSet`, or use `BTreeMap`/`BTreeSet` |
| Fails only when run after another specific test | Mutated `static`, `OnceLock`, global logger, or DB table | Construct fresh per-test instances; give each DB test its own transaction/schema |

## Handling `HashMap` Order Cleanly

```rust
// BAD: flaky because HashMap iteration order is randomized
// assert_eq!(collect_keys(&map), vec!["alpha", "beta"]);

// GOOD: sort or compare sets
let mut keys = collect_keys(&map);
keys.sort();
assert_eq!(keys, vec!["alpha", "beta"]);
```

## Isolating Subprocess Env / CWD Tests

When testing a binary's real environment-variable or working-directory handling, spawn it as a child process so the test runner's own process state is never mutated:

```rust
use std::process::Command;

#[test]
fn cli_reads_config_from_env() {
    let tmp = tempfile::tempdir().unwrap();
    let out = Command::new(env!("CARGO_BIN_EXE_my_cli"))
        .current_dir(tmp.path())
        .env("MY_CLI_MODE", "strict")
        .output()
        .unwrap();
    assert!(out.status.success());
}
```
