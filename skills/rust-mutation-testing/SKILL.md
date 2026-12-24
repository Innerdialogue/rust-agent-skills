---
name: rust-mutation-testing
description: Use cargo-mutants to measure test effectiveness in Rust — expose weak assertions and untested branches where broken logic still passes cargo test, target high-risk modules or PR diffs, and triage survived mutants cleanly without wasting time on equivalent mutants. Use when auditing test quality on critical code (auth, billing, parsers, state machines) or checking whether high line coverage actually catches bugs.
---

# Rust Mutation Testing

Line coverage proves a line executed; mutation testing proves your tests actually *catch* a bug on that line. `cargo-mutants` injects small, realistic faults (flipping `==` to `!=`, replacing a return value with `Default::default()`, deleting a match arm or statement) and re-runs `cargo test` to see which mutants survive (`MISSED`).

## When to Use (and When Not To)

**Use when:**
- Auditing test strength on high-risk logic: authorization/auth checks, financial/billing math, parsers, state transitions, validation rules, and security boundaries.
- Reviewing a PR diff (`cargo mutants --in-diff`) where new logic has tests that might only assert "returns `Ok`" without checking the actual result.
- Line coverage looks high (80–95%) yet regressions keep slipping through.

**Do not use when:**
- Running blindly across an entire 100k-LOC workspace on every commit — mutation testing compiles and tests each mutant, so unscoped runs are slow. Scope by `--file`, `--in-diff`, or `--package`.
- Code is pure boilerplate, logging/tracing, `Debug`/`Display` formatting, or trivial glue where mutations produce noisy equivalent or uninteresting mutants.
- Your baseline `cargo test` is already red or flaky — fix baseline stability first.

## Core Rules

1. **Ensure a fast, green, deterministic baseline first.** `cargo-mutants` runs `cargo test` once up front; if baseline tests are flaky, every mutant result is untrustworthy.
2. **Scope tightly to high-risk modules or the active diff.** Use `--in-diff`, `-f src/auth.rs`, or `--re <pattern>` so runs complete in seconds to minutes instead of hours.
3. **Inspect every `MISSED` mutant and classify it honestly:**
   - **Missing/weak test (most common):** write a targeted test that fails against the mutant and passes on real code.
   - **Dead or redundant code:** if deleting a branch or changing a condition truly cannot change observable behavior, simplify/remove the redundant code.
   - **Equivalent mutant / non-critical telemetry:** exclude selectively with `#[mutants::skip]` or `.cargo/mutants.toml` regexes rather than writing contrived tests.
4. **Never chase 100% mutant kill rate blindly.** Prioritize catching every mutant in correctness-critical functions (permissions, boundary checks, money math, error handling) and skip logging/metrics/formatting noise.
5. **Investigate `TIMEOUT` mutants.** A timeout usually means a mutation created an infinite loop (e.g., changing `i += 1` to `i -= 1`); that counts as caught, not missed, unless your test suite itself is excessively slow.

## Before / After

### Bad: test executes the function (100% line coverage) but lets a mutant survive

```rust
pub fn can_withdraw(balance: u64, amount: u64) -> bool {
    amount > 0 && amount <= balance
}

#[test]
fn weak_withdraw_test() {
    // Only tests happy path and obvious overflow;
    // Mutant changing `<=` to `<` or `amount > 0` to `true` SURVIVES!
    assert!(can_withdraw(100, 50));
    assert!(!can_withdraw(100, 150));
}
```

### Good: boundary assertions kill every boundary and boolean mutant

```rust
#[test]
fn withdraw_boundaries() {
    assert!(!can_withdraw(100, 0), "zero withdrawal must be rejected");
    assert!(can_withdraw(100, 100), "exact balance withdrawal must succeed");
    assert!(!can_withdraw(100, 101), "overdraft must be rejected");
}
```

### Essential Commands

```bash
# Install cargo-mutants
cargo install --locked cargo-mutants

# List mutants without running them (fast dry-run to check scope)
cargo mutants --list -f src/billing.rs

# Run mutation testing on one high-risk file
cargo mutants -f src/billing.rs

# Mutate only lines touched in the current git diff
git diff main > /tmp/pr.diff
cargo mutants --in-diff /tmp/pr.diff

# Speed up runs with cargo-nextest and parallel jobs
cargo mutants -f src/billing.rs --test-tool=nextest -j 4
```

## Common Anti-Patterns

- **Running `cargo mutants` on the entire workspace without filters.** Wastes minutes mutating CLI argument parsers, logging macros, and `Display` impls.
- **Ignoring `MISSED` mutants in security/auth checks.** A surviving mutant that replaces `is_admin(user)` with `true` is a flashing alarm that your negative auth test is missing.
- **Writing brittle tests just to kill a logging or capacity-hint mutant.** Mutating `Vec::with_capacity(n)` or `tracing::debug!` is usually equivalent/observable-only-in-perf — exclude via `.cargo/mutants.toml`, do not assert internal `Vec::capacity()`.
- **Running mutation testing with a slow integration suite when unit tests suffice.** Pass `-- --lib` (or `--test unit_tests`) to `cargo mutants` when mutating pure unit-tested modules so each mutant runs in milliseconds.

## Stop Rules

- **Stop and fix flakiness first** if `cargo-mutants` reports baseline failures or inconsistent `MISSED`/`CAUGHT` outcomes across re-runs.
- **Stop and narrow scope (`-f` / `--in-diff`)** if `cargo mutants --list` shows more than ~200 mutants for a routine local check.
- **Stop and report `Not run`** if `cargo-mutants` is not installed in the current environment.

## References

- [references/cargo-mutants-workflow.md](references/cargo-mutants-workflow.md) — Scoping flags, `.cargo/mutants.toml` configuration, `nextest` integration, and reading `mutants.out/` reports.
- [references/triaging-survived-mutants.md](references/triaging-survived-mutants.md) — Decision tree for classifying `MISSED` mutants (weak test vs dead code vs equivalent mutant) and using `#[mutants::skip]`.
