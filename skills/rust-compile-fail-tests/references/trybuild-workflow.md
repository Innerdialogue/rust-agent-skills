# `trybuild` Workflow and Diagnostic Stability

## Standard Layout

```text
tests/
  compile_fail.rs
  ui/
    valid_usage.rs          # t.pass(...)
    guard_not_send.rs       # t.compile_fail(...)
    guard_not_send.stderr   # committed expected rustc output
    double_commit.rs
    double_commit.stderr
```

## Test Harness

```rust
// tests/compile_fail.rs
#[test]
fn ui() {
    let t = trybuild::TestCases::new();
    t.pass("tests/ui/valid_*.rs");
    t.compile_fail("tests/ui/fail_*.rs");
}
```

## Managing `rustc` Version Drift in CI

Because `rustc` periodically improves error wording, running `trybuild` on arbitrary nightly/beta toolchains causes noisy failures. Two clean strategies:

1. **Pin a dedicated UI-test CI job to a specific stable toolchain** (e.g., `rust-version = "1.85.0"` or a fixed `stable` version in GitHub Actions) and run `cargo test --test compile_fail` there.
2. **Gate locally/CI via `rustversion` or an env var** when contributors run on varying toolchains:

```rust
#[test]
fn ui() {
    if std::env::var_os("RUN_UI_TESTS").is_none() {
        return;
    }
    let t = trybuild::TestCases::new();
    t.compile_fail("tests/ui/*.rs");
}
```

Or use `#[rustversion::attr(not(stable(1.85)), ignore)]` so `cargo test` stays green on other versions while CI enforces the exact pinned version.

## Debugging `trybuild` Failures

- Run `TRYBUILD=wip cargo test --test compile_fail` to inspect generated output in `wip/` without overwriting committed `.stderr` files.
- Always check the exit status and exact error code (`error[E0277]`, `error[E0597]`, etc.) in the `.stderr` file before committing.
