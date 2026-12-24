# Pre-Handoff Cargo Gate

The gate proves that the final branch tree builds, tests, and documents correctly across the feature legs the crate supports. Run it after the last edit and again on the merged result for a local merge.

## Required commands

| Command | What it catches that the previous step misses |
|---------|-----------------------------------------------|
| `cargo check --all-targets` | Compile errors in tests, examples, benches, and binaries that `cargo check` alone skips. |
| `cargo test` | Default-feature unit, integration, and doctest failures. |
| `cargo test --no-default-features` | Code that calls a default-feature-gated item without `#[cfg(feature = ...)]`; missing `std` support in `no_std`-capable crates. |
| `cargo test --all-features` | Optional code paths, feature-combination conflicts, and doctests that only compile with optional features on. |
| `cargo test --doc` | Doctest failures, reported on their own line in the evidence summary. |
| `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps` | Broken intra-doc links and malformed docs, which plain `cargo doc` reports only as warnings. |

Add `--workspace` in workspaces. Crates that support several optional features should also test each feature on its own (`cargo test --no-default-features --features <name>`) when the project documents those combinations.

Treat compiler or rustdoc **warnings** in required commands as findings to review, even when the exit code is 0.

## Optional commands (only when installed)

| Command | Purpose | When missing |
|---------|---------|--------------|
| `cargo fmt --all --check` | Formatting matches the project style. | Report `Not run`. |
| `cargo clippy --all-targets --all-features -- -D warnings` | Lint findings, including `dbg_macro`, `todo`, and `unimplemented` restriction lints if the project enables them. | Report `Not run`. |
| `cargo semver-checks` | Public API breaks in library crates compared with the last release. | Report `Not run`. |
| `cargo msrv verify` | Declared `rust-version` is still accurate. | Report `Not run`. |

Do not install tools without asking. A missing optional tool never blocks the menu, but it must be listed as `Not run`.

## Freshness and staleness

- Record the commit hash and `git status` at the time of the gate.
- Any later edit, rebase, or merge makes the gate stale. Re-run it.
- For Option 1, run the gate on the feature branch **and** on the merged base branch.

## Evidence summary template

```
Pre-handoff Cargo gate for <branch> at <commit>
Toolchain: <rustc --version>, <cargo --version>
- cargo check --all-targets: Passed
- cargo test: Passed (<n> tests)
- cargo test --no-default-features: Passed
- cargo test --all-features: Passed
- cargo test --doc: Passed
- RUSTDOCFLAGS="-D warnings" cargo doc --no-deps: Passed
- cargo fmt --all --check: Not run (not installed)
- cargo clippy --all-targets --all-features -- -D warnings: Not run (not installed)
- cargo semver-checks: Not run (not installed)
Hygiene: <findings fixed / accepted exceptions>
```
