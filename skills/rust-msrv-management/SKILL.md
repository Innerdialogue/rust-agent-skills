---
name: rust-msrv-management
description: Set, enforce, and bump the minimum supported Rust version (MSRV) of a crate or workspace — declare rust-version (or inherit [workspace.package].rust-version), use the MSRV-aware resolver (resolver = "3" / incompatible-rust-versions), test the MSRV in CI with a pinned toolchain, keep Clippy's msrv aligned, handle transitive dependency MSRV bumps (pin, vendor, upgrade, lockfile for bins vs libs), and decide and document whether an MSRV bump is minor or major.
---

# Rust MSRV Management

## Overview

The MSRV is the oldest Rust toolchain a crate promises to build with. It is a compatibility contract with users on distro toolchains, embedded SDKs, and slow-moving CI. It breaks quietly: a dependency's patch release, a `cargo update`, or a Clippy suggestion can raise it without any API change. Treat `rust-version` as a declared, tested, documented promise.

## When to Use (and When Not To)

Use this skill when:

- Adding or changing `rust-version` in `Cargo.toml`, or centralising it with `[workspace.package]`.
- Setting up or fixing CI that must prove the crate builds on its MSRV.
- A build fails only on an older toolchain, or a dependency update raised the effective MSRV.
- Choosing `resolver = "2"` vs `"3"`, or configuring `incompatible-rust-versions`.
- Deciding the SemVer level and changelog/README wording for an MSRV bump.
- Clippy suggests APIs or syntax newer than the declared MSRV.

Do **not** use this skill for:

- General dependency upgrades where MSRV is not the concern (see `rust-dependency-upgrade`).
- Classifying other SemVer breaks such as API or trait-bound changes (see `rust-semver-and-breaking-changes`).
- Fixing borrow-checker or type errors unrelated to toolchain version.

## Core Rules

1. **Declare it.** Every published crate sets `rust-version` in `[package]`. In a workspace, declare it once in `[workspace.package]` and inherit with `rust-version.workspace = true`.
2. **Prove it in CI.** A dedicated job builds and tests on the exact MSRV toolchain. "Builds on stable" proves nothing about the MSRV.
3. **Never raise the MSRV by accident.** A dependency update, feature, or refactor that needs a newer compiler is an MSRV bump: deliberate and reviewed.
4. **Keep MSRV changes separate.** Do not mix an MSRV bump with edition changes, resolver changes, or unrelated upgrades in one step.
5. **Align the tools.** Clippy reads `package.rust-version` automatically. If `clippy.toml` sets `msrv`, it must equal `rust-version`.
6. **Document the policy.** README and changelog state the current MSRV and when it may change.
7. **Libraries cannot rely on their lockfile.** Downstream users resolve fresh; a committed `Cargo.lock` in a library does not shield them from a transitive dependency's MSRV bump.

## Workflow

### Step 1: Inventory

Record for the crate and each workspace member:

- `edition`, `resolver`, `rust-version` (declared or inherited), `clippy.toml` `msrv`.
- CI toolchain matrix (stable, beta, nightly, MSRV job) and whether the MSRV job pins an exact version.
- Whether `Cargo.lock` is committed (typical for binaries/workspaces, optional for libraries).
- Any MSRV policy in README or CONTRIBUTING.

List declared dependency MSRVs to see what sets the floor:

```sh
cargo metadata --format-version 1 \
  | jq -r '.packages[] | select(.rust_version != null) | "\(.rust_version)\t\(.name) \(.version)"' \
  | sort -V
```

Without `jq`, inspect `cargo metadata` output directly. Dependencies without `rust_version` are unannotated, not necessarily old-compatible.

### Step 2: Declare and inherit

Before (member carries its own value and can drift):

```toml
# crates/acme-core/Cargo.toml
[package]
name = "acme-core"
version = "0.4.0"
edition = "2021"
rust-version = "1.74"
```

After (single source of truth):

```toml
# Cargo.toml (workspace root)
[workspace]
members = ["crates/*"]
resolver = "3"

[workspace.package]
edition = "2021"
rust-version = "1.75"
```

```toml
# crates/acme-core/Cargo.toml
[package]
name = "acme-core"
version = "0.4.0"
edition.workspace = true
rust-version.workspace = true
```

- `rust-version` accepts `"1.75"` or `"1.75.0"`; use one style across the workspace.
- The value is the minimum supported toolchain, not the one you develop on.
- A virtual workspace root has no `[package]`; use `[workspace.package]`.
- `cargo publish` packages the inherited value into the published manifest.

### Step 3: Use the MSRV-aware resolver

Cargo's MSRV-aware resolver (stable since Cargo 1.84) prefers dependency versions whose declared `rust-version` is compatible with the Rust version in use, and falls back to incompatible versions when no compatible candidate exists.

- `resolver = "3"` is the default for `edition = "2024"`.
- `edition = "2021"` defaults to `resolver = "2"`. Opt in explicitly at the **workspace root** (resolver is workspace-wide):

```toml
[workspace]
members = ["crates/*"]
resolver = "3"
```

- Tune behaviour in `.cargo/config.toml`:

```toml
[resolver]
incompatible-rust-versions = "fallback"   # "allow" ignores dependency rust-version
```

- On Cargo 1.84, `cargo update` ignored MSRV-aware resolution; Cargo 1.85 fixed that so `cargo update` respects it. On older Cargo, review the `Cargo.lock` diff after every update.

The resolver is a convenience, not a proof. Dependencies that omit `rust-version` or understate it still slip through. The pinned MSRV CI job is the source of truth.

### Step 4: Test the MSRV in CI

Pin the exact toolchain.

```yaml
# .github/workflows/msrv.yml (illustrative)
jobs:
  msrv:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: dtolnay/rust-toolchain@1.75.0
      - run: cargo check --workspace --all-targets --locked
      - run: cargo test --workspace --locked
```

Local equivalent:

```sh
cargo +1.75.0 check --workspace --all-targets --locked
cargo +1.75.0 test --workspace --locked
cargo +1.75.0 check --workspace --all-targets --no-default-features --locked
cargo +1.75.0 check --workspace --all-targets --all-features --locked
```

Caveats:

- **`--locked` requires a lockfile** and tests exactly the committed resolution. Good for reproducibility.
- **Libraries should also test unlocked on the MSRV.** Refresh the lockfile with a current Cargo, then build with the MSRV toolchain. A failure only in the unlocked run means a newer compatible dependency release raised the floor for downstream users.
- **`cargo update -Z minimal-versions` / `cargo minimal-versions` is not an MSRV test.** It resolves dependency versions to their lowest allowed bounds (nightly-only flag or third-party subcommand) and often fails for unrelated reasons. Use it to validate lower bounds, separately.
- **Old Cargo lacks newer flags.** Keep MSRV jobs to plain `check`, `build`, `test`, `doc`.
- **Dev-dependencies count.** Tests and benches must compile on the MSRV, or be excluded deliberately and documented.
- Optional: `cargo msrv` (third-party) finds the real minimum by bisection. If not installed, report `Not run`.

### Step 5: Keep Clippy aligned

```toml
# clippy.toml
msrv = "1.75"
```

- With `package.rust-version` set, Clippy already knows the MSRV; add `clippy.toml` only for a deliberate override, kept identical.
- Without either, Clippy on a new toolchain may suggest APIs stabilised after your MSRV (for example `LazyLock`, stabilised in 1.80), and the suggestion breaks the MSRV job.
- Run Clippy on a current toolchain with the MSRV configured; Clippy itself need not run on the old toolchain.

### Step 6: Handle a transitive dependency MSRV bump

Symptoms after `cargo update`, or in an unlocked MSRV build: `package \`x vN\` cannot be built because it requires rustc A.B`, `feature \`...\` is unstable`, unknown `std` items, or new syntax errors inside a dependency.

```sh
cargo tree -i <suspect-crate>                                   # who pulls it in
cargo update -p <suspect-crate> --precise <older-version>       # test a candidate rollback locally
```

| Option | When | Cost |
|--------|------|------|
| **Pin back** (`dep = ">=a, <b"`) | Older version is sound | Blocks fixes; bounds fragment downstream resolution |
| **Patch/fork** (`[patch.crates-io]`) | Small temporary upstream fix | Maintenance; `[patch]` in a library does not apply to downstream users |
| **Raise your MSRV** | Policy allows it | Compatibility change; needs a SemVer decision |
| **Make it optional** | Only one feature needs it | Feature-matrix complexity |
| **Replace or vendor** | Small crate, stdlib alternative exists | Code you maintain |

Binary vs library:

- **Binary/application with committed lockfile:** the lockfile pins transitive versions for your builds. Still keep the lockfile buildable on the declared MSRV.
- **Library:** consumers ignore your lockfile. If a compatible dependency release needs a newer compiler, downstream builds on your MSRV break while your locked CI stays green. Verify with an unlocked MSRV build.

Before:

```toml
[dependencies]
small-dep = "1.2"
```

After (temporary upper bound while a policy decision is pending; record the reason):

```toml
[dependencies]
# 1.4+ requires Rust 1.80; hold below it until the MSRV policy allows a bump.
small-dep = ">=1.2, <1.4"
```

Upper bounds in libraries are a last resort. Prefer a scheduled MSRV bump or replacing the dependency. Full matrix: [CI, resolver, and dependency MSRV playbook](references/ci-and-dependency-msrv.md).

### Step 7: Bump the MSRV deliberately

1. Confirm the new MSRV is required (needed feature, dependency, or edition), not just convenient.
2. Decide minor vs major from the documented policy ([MSRV policy and SemVer decisions](references/msrv-policy.md)). Cargo enforces no SemVer rule for `rust-version`. A common library convention treats an MSRV increase as non-breaking and ships it in a minor release with a changelog note; a written project promise overrides convention.
3. Do not bump the MSRV in a patch release unless policy explicitly permits it.
4. Update together: `rust-version`, `clippy.toml` `msrv`, CI toolchain pin, README policy text, changelog.
5. Run the gates on the new MSRV toolchain and on stable.

### Verification gates

```sh
cargo +<msrv> check --workspace --all-targets --locked
cargo +<msrv> test --workspace --locked
cargo +<msrv> check --workspace --all-targets --no-default-features --locked
cargo +<msrv> check --workspace --all-targets --all-features --locked
cargo check --workspace --all-targets            # current stable
cargo clippy --workspace --all-targets -- -D warnings
```

If the MSRV toolchain is unavailable and cannot be installed, report those gates as `Not run`. Never claim the MSRV holds without running them.

## Before / After Examples

**Clippy suggestion beyond the MSRV** (declared MSRV 1.75):

Before (`LazyLock` needs 1.80):

```rust
use std::sync::LazyLock;

static CONFIG: LazyLock<Config> = LazyLock::new(Config::load);
```

After (`OnceLock` is available since 1.70):

```rust
use std::sync::OnceLock;

static CONFIG: OnceLock<Config> = OnceLock::new();

fn config() -> &'static Config {
    CONFIG.get_or_init(Config::load)
}
```

**Undeclared MSRV**

Before:

```toml
[package]
name = "acme-cli"
version = "1.3.0"
edition = "2021"
```

After:

```toml
[package]
name = "acme-cli"
version = "1.3.0"
edition = "2021"
rust-version = "1.75"   # proven by the CI job "msrv"
```

## Common Anti-Patterns

| Anti-pattern | Why it hurts | Do instead |
|--------------|--------------|------------|
| No `rust-version` in a published crate | Users learn the floor from compile errors | Declare and test it |
| Each workspace member sets its own value | Members drift; CI tests the wrong floor | `[workspace.package]` + inheritance |
| "MSRV" job runs `stable` or a floating channel | Never exercises the old compiler | Pin exact `1.xx.y` |
| Trusting `resolver = "3"` alone | Unannotated dependencies still raise the floor | Keep a pinned MSRV job |
| Using minimal-versions as the MSRV check | Tests dependency lower bounds, not compiler version | Separate jobs and purposes |
| Library assumes its `Cargo.lock` protects users | Downstream resolves fresh | Also test unlocked on the MSRV |
| `clippy.toml` `msrv` differs from `rust-version` | Suggestions target the wrong floor | Keep equal, or drop the override |
| MSRV bump hidden in a dependency PR or patch release | Unreviewed compatibility change | Separate, documented change |
| Exact pins on many dependencies | Blocks fixes; duplicates downstream | Narrow bounds only if needed, or raise MSRV |

## Stop Rules

Stop and ask the user or maintainer when:

- There is no MSRV policy and the change would raise the MSRV. Ask which release type should carry it.
- Keeping the MSRV means pinning a dependency version with a known security advisory.
- The MSRV toolchain cannot be installed or run. Report those gates as `Not run`.
- An MSRV bump would also require an edition change. Propose separate, ordered steps.
- The change conflicts with a written support promise (for example "MSRV fixed for the 2.x series").

Defer elsewhere for dependency upgrade mechanics (`rust-dependency-upgrade`), full SemVer classification (`rust-semver-and-breaking-changes`), and publish metadata (`rust-crate-publishing-checklist`).

## References

- [MSRV policy and SemVer decisions](references/msrv-policy.md)
- [CI, resolver, and dependency MSRV playbook](references/ci-and-dependency-msrv.md)
