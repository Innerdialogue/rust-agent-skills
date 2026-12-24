# Cargo Gate Matrix

Map every claim to the exact fresh Cargo command(s) required to prove it. Report each applicable gate as `Passed`, `Failed`, or `Not run`—never infer one gate from another.

## 1. Core Gates

| Gate | Exact Command | What It Proves | Common False Assumption |
|---|---|---|---|
| **Format** | `cargo fmt --check` | Matches project `rustfmt` style (`rustfmt.toml` / defaults). | Optional: mark `Not run` if `rustfmt` is not installed. |
| **Compile (all targets)** | `cargo check --all-targets` | Lib, bins, unit tests, integration tests, examples, and benches type-check. | Plain `cargo check` skips tests, examples, and benches. |
| **Lint** | `cargo clippy --all-targets -- -D warnings` | Zero Clippy or compiler warnings across all targets. | Optional: mark `Not run` if `clippy` is not installed. |
| **Tests + Doctests** | `cargo test` (or `cargo test -p <crate>`) | Unit tests, integration tests, and library doctests execute and pass. | `cargo test --lib` skips integration tests and doctests; filtered runs do not prove the full suite. |
| **Docs** | `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps` | Zero rustdoc warnings (including broken intra-doc links). | `cargo test` does not check intra-doc links or doc HTML warnings. |

## 2. Feature & Workspace Gates

Run these whenever the crate defines Cargo features or belongs to a Cargo workspace:

| Scope | Exact Command | What It Catches |
|---|---|---|
| **No default features** | `cargo test --no-default-features` | Hidden reliance on default features or `std`. |
| **Specific optional feature** | `cargo test --no-default-features --features <feat>` | Broken `#[cfg(feature = "...")]` imports, tests, or non-additive logic. |
| **All features** | `cargo test --all-features` | Feature-unification conflicts or duplicate trait impls when features combine. |
| **Workspace-wide** | `cargo test --workspace` | Downstream workspace crate breakage from a shared library edit. |

Do not blindly pass `--all-features` if the crate defines mutually exclusive features (check `Cargo.toml` first and test valid combinations explicitly).

## 3. Optional Release / Library Gates

Mark `Not run` (with reason) when unavailable or out of scope for the task:

| Gate | Exact Command | What It Proves |
|---|---|---|
| **Semver check** | `cargo semver-checks check-release` | No unintended public-API semver breakage against the prior release (requires `cargo-semver-checks`). |
| **Package contents** | `cargo package --list` | Exact file list included in a published crate (catches stray fixtures, lockfiles, or missing assets). |
| **MSRV check** | `cargo +<msrv> check --all-targets` | Crate still compiles on `package.rust-version` (requires that toolchain installed). |

## 4. Reporting Template

Always report exact commands, scope, and status:

```text
Toolchain: rustc X.Y.Z, cargo X.Y.Z
- cargo check --all-targets (-p my_crate): Passed
- cargo test (-p my_crate): Passed (12 unit, 4 integration, 2 doctests; 0 failed)
- RUSTDOCFLAGS="-D warnings" cargo doc --no-deps (-p my_crate): Passed
- cargo clippy --all-targets -- -D warnings: Not run (cargo clippy not installed)
- cargo fmt --check: Not run (cargo fmt not installed)
```
