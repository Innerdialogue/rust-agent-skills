# Triaging Survived (`MISSED`) Mutants

Work through `mutants.out/missed.txt` in priority order:

## Priority Order

1. **Auth, access control, validation, and cryptographic checks** — any `MISSED` boolean flip (`true`/`false`, `==`/`!=`) is a critical test gap.
2. **Financial, quota, rate-limit, and boundary arithmetic** — `<` vs `<=`, `+` vs `-`, off-by-one guards.
3. **State-machine transitions and error-recovery branches** — deleted statements or short-circuited `Ok(())` returns.
4. **Everything else** — triage selectively.

## Decision Tree for Each `MISSED` Mutant

1. **Can an external caller observe the difference?**
   - **Yes** -> Your test suite has a real blind spot. Write the smallest test that fails when the mutant is applied and passes on the real code.
   - **No, because the branch is unreachable / redundant** -> Simplify or delete the dead code.
   - **No, because it is a true equivalent mutant** (e.g., `x * 1`, `Vec::with_capacity(n)` vs `Vec::new()`, logging-only side effect) -> Skip it cleanly.

## Skipping Specific Functions

When a function is genuinely non-behavioral (e.g., metrics emission, debug formatting, perf hint), annotate it using the tiny `mutants` attribute crate (or add a regex in `.cargo/mutants.toml`):

```toml
[dependencies]
mutants = "0.0.3"
```

```rust
#[mutants::skip]
fn emit_timing_metric(label: &str, elapsed_ms: u64) {
    // Telemetry only; not part of correctness contract
}
```

Avoid slapping `#[mutants::skip]` on business logic just to make `missed.txt` empty — that defeats the entire purpose of mutation testing.
