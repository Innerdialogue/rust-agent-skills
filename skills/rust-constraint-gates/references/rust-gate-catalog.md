# Rust Gate Catalog

Each gate lists the rule it enforces, how to turn it on, the command that gives the verdict, and notes. Prefer manifest configuration over command-line flags so local runs and CI agree.

## Compiler lints (`rustc`)

| Rule | Gate | Where | Notes |
|------|------|-------|-------|
| No `unsafe` in this crate | `unsafe_code = "forbid"` | `[lints.rust]` or `#![forbid(unsafe_code)]` | `forbid` cannot be relaxed by `#[allow]` in the crate. Does not affect dependencies. |
| Every public item is documented | `missing_docs = "deny"` | `[lints.rust]` | Noisy on existing crates; ratchet module by module. |
| `#[must_use]` results are not dropped | `unused_must_use = "deny"` | `[lints.rust]` | Warn by default; denying makes ignored `Result`s and `#[must_use]` builders fail. |
| No unused code | `dead_code`, `unused_imports` = `"deny"` | `[lints.rust]` | Default warnings; deny in CI once clean. |
| Future-compatibility problems fail | `future_incompatible = "deny"` | `[lints.rust]` | Lint group. |
| Anonymous `dyn Trait` lifetimes explicit | `rust_2018_idioms = "warn"/"deny"` | `[lints.rust]` | Lint group. |

Verdict command: `cargo check --workspace --all-targets`. Manifest lints also apply to `cargo test`, `cargo clippy`, and `cargo doc`.

### `[lints]` vs crate attributes

```toml
# workspace root
[workspace.lints.rust]
unsafe_code = "forbid"

[workspace.lints.clippy]
unwrap_used = "warn"

# each member crate
[lints]
workspace = true
```

- Requires Cargo 1.74+.
- Workspace lints keep one source of truth; members opt in with `[lints] workspace = true`.
- A member can override an inherited lint by listing it explicitly, which is visible in review.
- Command-line flags such as `-D warnings` or `--cap-lints` can change effective levels; record the exact command.

## Clippy lints

| Rule | Lint | Group |
|------|------|-------|
| No `.unwrap()` | `clippy::unwrap_used` | restriction |
| No `.expect(..)` | `clippy::expect_used` | restriction |
| No `panic!` | `clippy::panic` | restriction |
| No `todo!` / `unimplemented!` | `clippy::todo` / `clippy::unimplemented` | restriction |
| No leftover `dbg!` | `clippy::dbg_macro` | restriction |
| No `println!` in library code | `clippy::print_stdout`, `clippy::print_stderr` | restriction |
| No indexing that can panic | `clippy::indexing_slicing` | restriction |
| No wildcard dependencies | `clippy::wildcard_dependencies` | cargo |

Verdict command: `cargo clippy --workspace --all-targets -- -D warnings` (after the lints are set in `[lints.clippy]`), or ad hoc `cargo clippy -- -W clippy::unwrap_used` to measure.

Notes:

- Restriction lints are allow-by-default. `clippy::panic` fires on `unwrap`/`expect` too, so enabling all of them double-reports.
- `unwrap_used` also fires inside `#[cfg(test)]` code. Allow it for tests with `#![cfg_attr(test, allow(clippy::unwrap_used))]` or `clippy.toml` setting `allow-unwrap-in-tests = true`.
- Clippy is optional in minimal toolchains; report `Not run` if `cargo clippy --version` fails.

## Rustdoc gates

| Rule | Command |
|------|---------|
| No broken intra-doc links or rustdoc warnings | `RUSTDOCFLAGS="-D warnings" cargo doc --workspace --no-deps` |
| Public API documented | `missing_docs = "deny"` plus the doc command above |

## Boundary and dependency gates

| Rule | Gate | Command |
|------|------|---------|
| Internal modules are not public API | Private modules + `pub use` facade; `pub(crate)` for crate-internal sharing | `cargo check`; optionally `cargo public-api` / `cargo semver-checks` to see the exported surface |
| Layering between crates | Dependency direction in `[dependencies]`: lower layers do not list upper layers | `cargo metadata --format-version 1 --no-deps` inspected by a test, or `cargo tree -p <crate> --depth 1` |
| No dependency cycles | Workspace dependency graph | `cargo tree` / metadata test |
| Every feature combination builds | Feature matrix | `cargo check --no-default-features`, `cargo check --all-features`, `cargo check --features <f>` for each feature |
| Declared MSRV holds | `rust-version` in `Cargo.toml` | Build with that toolchain; `cargo msrv` (optional) |

## Optional ecosystem gates

Mark each `Not run` when the tool is not installed; do not install tools without the user's agreement.

| Tool | Rule | Command |
|------|------|---------|
| `cargo-deny` | Licence allow-list, RustSec advisories, banned/duplicate crates, allowed sources | `cargo deny check` |
| `cargo-semver-checks` | No accidental public API breaks vs the published version | `cargo semver-checks` |
| `cargo-msrv` | Finds or verifies the minimum supported Rust version | `cargo msrv verify` |
| `cargo-hack` | Powerset or each-feature builds | `cargo hack check --feature-powerset --no-dev-deps` |
| `cargo-public-api` | Lists the public API for review | `cargo public-api` (needs nightly) |

## Choosing a rung

1. Can the type system make the violation unrepresentable? Use a type-system gate.
2. Otherwise, is there a `rustc` or Clippy lint for it? Configure it in `[lints]`.
3. Otherwise, is it a dependency, feature, or visibility rule? Use a boundary gate.
4. Otherwise, write an executable architecture test in `tests/`.
