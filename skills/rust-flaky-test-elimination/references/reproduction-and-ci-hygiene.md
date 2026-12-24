# Reproducing Flakes and Stress-Testing Fixes

## 1. Diagnose Thread-Contention Flakes

```bash
# Step 1: Compare single-threaded vs high-parallelism runs
cargo test -- --test-threads=1
cargo test -- --test-threads=16
```

If `--test-threads=1` always passes and `--test-threads=16` fails, you almost certainly have shared process-global state (env vars, CWD, static globals, hardcoded ports, or shared temp paths).

## 2. Stress-Run a Suspect Test

With `cargo-nextest` (recommended — runs each test in its own process and has built-in stress mode):

```bash
# Run one test 100 times in parallel until first failure
cargo nextest run my_flaky_test --stress-count 100 --fail-fast

# Or stress for a fixed duration
cargo nextest run my_flaky_test --stress-duration 30s
```

With plain `cargo test` (no extra tools required):

```bash
# Run 50 consecutive iterations in parallel, stopping on first failure
for i in $(seq 1 50); do
  cargo test my_flaky_test -- --nocapture || { echo "Failed on run $i"; break; }
done
```

## 3. Why `cargo-nextest` Alone Is Not a Substitute for Fixing Root Causes

`cargo-nextest` isolates each test into its own OS process, which masks in-process `static` and env-var races. That is great for CI speed, **but** `cargo test` still runs tests in parallel threads within one process. Always ensure your tests also pass cleanly under standard `cargo test` so downstream users and contributors never hit flakes.
