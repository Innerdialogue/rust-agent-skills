# Incremental Step & Rollback Checklist

Keep every structural refactor step small enough to verify in seconds and revert cleanly without collateral damage.

## Before Starting
- [ ] Refactor goal is separated from feature work and bug fixes.
- [ ] Preservation boundary is written down (public paths, signatures, auto-traits, errors, drop order, features, macros).
- [ ] Characterization/contract tests exist in `tests/*.rs` (external consumer view) and pass on the unmodified code.
- [ ] Baseline `cargo check --all-targets` and `cargo test` are recorded green.

## For Each Atomic Step
- [ ] Touch **one** ownership or module boundary (e.g. extract one submodule with `pub use` re-exports, or consolidate one internal helper).
- [ ] Keep all existing characterization and contract tests **unmodified**.
- [ ] Run fresh Cargo gates (`cargo check --all-targets`, `cargo test`, plus affected feature flags / workspace checks).
- [ ] Confirm zero new compiler warnings.

## Immediate Stop & Rollback Triggers
Revert the current step immediately and re-plan if ANY of these occur:
- [ ] An unmodified characterization or contract test fails (behaviour, error variant/message, or drop order changed).
- [ ] A compile-time `Send`/`Sync` or public path contract fails.
- [ ] Rust's orphan rules or trait coherence block the move unless a public trait or downstream impl breaks.
- [ ] An `unsafe` block's safety invariants are no longer locally provable.
- [ ] The edit starts requiring a new dependency, MSRV bump, or unrequested public breaking change.

## Final Proof Before Stopping
- [ ] `cargo check --all-targets` — Passed
- [ ] `cargo test` (unit, integration, doctests, plus relevant features/workspace) — Passed
- [ ] `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps` — Passed
- [ ] Optional `cargo clippy --all-targets -- -D warnings`, `cargo fmt --check`, `cargo semver-checks` — Passed or explicitly marked `Not run`
- [ ] Requested structure achieved — stop editing.
