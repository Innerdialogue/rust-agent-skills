# Evidence-Based Pushback and Stepwise Application

## Decision matrix

| Verification result | Trap check | Decision |
|---------------------|-----------|----------|
| Claim reproduces | Fix preserves all contracts | Apply stepwise |
| Claim reproduces | Proposed fix breaks a contract | Adapt: fix the issue differently, explain with evidence |
| Claim does not reproduce | — | Push back with the passing test/diagnostic, or clarify |
| Claim reproduces, but change is out of scope | — | Defer explicitly to a follow-up |
| Cannot verify (missing tool/target) | — | Say what is missing; do not apply on faith |

## Pushback structure

1. **Restate** the suggestion accurately in one sentence.
2. **Report the check**: exact command, exit status, and result.
3. **Cite evidence**:
   - Compiler: error code and message, e.g. `error[E0277]: ... cannot be sent between threads safely`, `error[E0308]: mismatched types ... expected `&str`, found `String``.
   - Contract test: test name and assertion or panic text.
   - Constraint: MSRV (`rust-version`), semver policy, feature matrix, documented safety invariant.
4. **Offer** the alternative: keep the current design, or propose a contract-preserving fix.

Keep it factual. Do not apologise at length, and do not agree performatively to avoid disagreement.

### Example: auto-trait break (fixture pair B)

> Suggestion: swap `Arc<Mutex<BTreeMap<..>>>` for `Rc<RefCell<BTreeMap<..>>>` to avoid atomic overhead. I applied it on a scratch copy: `cargo test --no-run` fails with `error[E0277]: `Rc<RefCell<BTreeMap<String, u64>>>` cannot be sent between threads safely` (and the matching `Sync` error), because `registry_can_be_shared_across_threads` asserts `Registry: Send + Sync` and moves a clone into `std::thread::spawn`. Keeping `Arc<Mutex<..>>`.

### Example: public API break (fixture pair C)

> Suggestion: change `normalize_key(key: impl AsRef<str>)` to take `&str`. On a scratch copy, the contract test fails to compile: `error[E0308]: mismatched types ... expected `&str`, found `String``, because downstream callers pass owned `String` keys. The generic parameter is part of the accepted public contract, so tightening it would be a breaking change. Keeping `impl AsRef<str>`.

## Scratch copies

To evaluate a risky suggestion without disturbing the working tree, apply it in a temporary copy (for example `git worktree add` or a copied directory) and run the gates there. Discard the copy afterwards.

## Stepwise application of valid fixes

1. Order: soundness/correctness → API/contract → simple fixes → style.
2. One review item per step.
3. For a confirmed bug: keep the regression test that failed before the fix.
4. After each step run fresh gates:

```sh
cargo check --all-targets
cargo test
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps
cargo clippy --all-targets -- -D warnings   # if installed
cargo fmt --check                          # if installed
```

5. Compare with the baseline. A newly failing gate means revert that step and re-evaluate.
6. Do not weaken tests, add `#[allow]`, loosen bounds, or change expected output to make a suggestion pass.

### Example: valid bug fix (fixture pair A)

The regression test fails before the fix with `byte index 2 is not a char boundary`. The fix walks down to the nearest char boundary with `str::is_char_boundary`, keeps the public signature `preview(&str, usize) -> &str`, and then passes `cargo test` and rustdoc.

## Response wording

- Valid and fixed: "Fixed: `preview` now rounds `max_bytes` down to a char boundary; added `preview_never_splits_a_multibyte_char`."
- Pushed back: restatement + check + evidence + alternative.
- Corrected pushback: "Checked again: the test fails on release builds. Applying the fix."

Avoid "You're absolutely right!", "Great point!", or "Let me implement that now" before verification.

## Reporting template

| # | Comment | Class | Verification (command → result) | Decision | Evidence |
|---|---------|-------|--------------------------------|----------|----------|
| 1 | … | correctness bug | `cargo test` → Expected Fail before, Passed after | applied | panic text |
| 2 | … | ownership trade-off | `cargo test --no-run` → `E0277` | pushed back | auto-trait assertion |
