---
name: rust-dependency-upgrade
description: Plan, perform, and verify safe incremental dependency upgrades in Rust crates and Cargo workspaces — inventory manifests and Cargo.lock, triage risk (semver, MSRV, feature unification, duplicates from cargo tree -d, public re-exports), upgrade one breaking dependency family at a time with fresh Cargo gates between steps, migrate renamed APIs and features, and stop or roll back on cascading breaks or duplicate incompatible types.
---

# Rust Dependency Upgrade

## Overview

A dependency upgrade in Rust is not just a version string change. Cargo resolves a graph, unifies features across that graph, and treats two semver-incompatible versions of one crate as two unrelated crates whose types never match. A bump that compiles in the default configuration can still break `--no-default-features`, break a downstream crate that sees a re-exported type, raise the MSRV, or leave a workspace with two copies of a type that crosses crate boundaries.

This skill upgrades dependencies **incrementally and reversibly**: record a baseline, change one thing, run the same gates, and keep each step small enough to revert on its own.

## When to Use

- Updating direct or transitive dependencies in a crate or workspace (`cargo update`, Dependabot/Renovate bumps, manual major upgrades).
- A major-version upgrade with breaking API, error-type, or feature changes.
- `cargo tree -d` shows duplicate versions, or rustc reports `two different versions of crate ... are being used`.
- An upgrade fails only under some feature combination, target, or toolchain.
- Preparing a changelog/semver assessment for a library whose public API exposes dependency types.

**When NOT to use:**

- Behaviour-preserving restructuring of your own code with no dependency change (`rust-safe-refactor`).
- Adding enforcement rules or lint gates (`rust-constraint-gates`).
- Diagnosing a runtime bug unrelated to a dependency change (`rust-systematic-debugging`).

## Core Rules

1. **Baseline before changing anything.** Record the exact commands and results on the current tree. Without a baseline you cannot tell an upgrade regression from a pre-existing failure.
2. **One variable per step.** Do not mix a dependency bump with an `edition` change, an MSRV (`rust-version`) bump, a resolver change, or unrelated refactors.
3. **One breaking dependency family per step.** Crates that must move together (e.g. a library and its companion macros/runtime crates) are one family; unrelated majors are separate steps.
4. **Fresh gates between steps.** Run the gate set after every step, not only at the end.
5. **Lockfile changes are deliberate.** Review the `Cargo.lock` diff; update only what the step intends (`cargo update -p <crate>`).
6. **Never weaken a gate to make an upgrade pass.** Do not delete tests, silence warnings, or drop feature legs.

## Workflow

### Phase 1: Inventory and risk triage

1. Read `Cargo.toml` (and every workspace member), `[workspace.dependencies]`, `[patch]`, `[replace]`, `[features]`, `resolver`, `edition`, and `rust-version`.
2. Record the baseline:
   ```sh
   cargo metadata --locked --format-version 1 >/dev/null   # manifest/lock consistency (if a lock exists)
   cargo tree -d                                          # duplicate versions before the upgrade
   cargo check --workspace --all-targets
   cargo test --workspace
   ```
3. Classify each candidate upgrade:
   - **Patch/minor** (`1.4.2 -> 1.5.0`): normally compatible, but check MSRV, feature changes, and yanked/unsound releases.
   - **Major** (`1.x -> 2.x`) or **0.x minor** (`0.3 -> 0.4`, which Cargo treats as breaking): read the changelog/migration guide and list removed, renamed, and changed items.
4. Assess risk factors (details in `references/inventory-and-risk-triage.md`):
   - **MSRV**: does the new version require a newer `rust-version` than the project supports?
   - **Feature unification**: features enabled by any crate in the graph apply to all users of that dependency; resolver `"2"`/`"3"` change which targets/dev-dependencies unify.
   - **Diamond duplicates**: will the new version coexist with an older incompatible version pulled by another dependency?
   - **Public re-exports**: if a dependency's type appears in your public API (returned, accepted, in a public field, or `pub use`d), a major bump of that dependency is a breaking change for *your* crate.

### Phase 2: Characterization / contract tests

Before touching manifests, make sure behaviour that must survive the upgrade is pinned by tests that do not depend on the dependency's version-specific API: public outputs, error messages your crate promises, serialization formats, feature-dependent behaviour. These tests must stay unchanged across the upgrade (see fixture pair A).

### Phase 3: Stepwise upgrade

For each step (details in `references/stepwise-upgrade-strategy.md`):

1. Change the requirement in `Cargo.toml` / `[workspace.dependencies]`. In a workspace, prefer one `[workspace.dependencies]` entry consumed with `dep.workspace = true` so members cannot drift onto different majors.
2. Update the lockfile deliberately: `cargo update -p <crate> --precise <version>` (or `cargo update -p <crate>`), then inspect `git diff Cargo.lock` (or a lockfile diff) for unintended transitive changes.
3. For breaking upgrades, migrate callers: renamed/removed functions, changed signatures, new error types (adapt at the boundary to preserve your public error contract), renamed or split feature flags (update `[features]` forwarding such as `dep/feature` and `dep?/feature`).
4. Run the gates (Phase 4). If they pass, the step is a candidate commit/checkpoint. If not, fix within this step or roll back this step only.

Keep `edition`, `resolver`, and MSRV bumps as separate steps before or after dependency work, each with its own gate run.

### Phase 4: Verification gates

Required gates after every step:

```sh
cargo check --workspace --all-targets
cargo test --workspace
cargo test --workspace --no-default-features
cargo test --workspace --all-features
RUSTDOCFLAGS="-D warnings" cargo doc --workspace --no-deps
cargo tree -d
```

For a single crate, drop `--workspace`. Compare `cargo tree -d` with the baseline: new duplicates of crates whose types cross boundaries are failures even if the build passes today.

Optional ecosystem gates, **only when installed**; report each missing tool as `Not run`:

| Tool | Purpose |
|------|---------|
| `cargo audit` | Known advisories in the resolved graph |
| `cargo deny check` | Advisories, licenses, bans, duplicate-version policy |
| `cargo outdated` | Remaining available upgrades |
| `cargo semver-checks` | Public API breaks in *your* library after the upgrade |
| `cargo hack --feature-powerset test` | Full feature-combination matrix |
| `cargo msrv` / `cargo +<msrv> check` | MSRV still holds |
| `cargo clippy`, `cargo fmt --check` | Lint/format regressions, including new deprecation warnings |

### Phase 5: Stop / rollback criteria

Stop the current step and roll it back (restore the previous manifest and `Cargo.lock`) when:

- The upgrade causes **cascading breaking changes** across unrelated crates or families that cannot be fixed within the step's scope.
- **Duplicate incompatible versions** appear and a type from the duplicated crate crosses a crate boundary (E0308 `mismatched types` ... `two different versions of crate`), and unifying requires upgrading dependencies you do not control or that are not yet released for the new major.
- The new version **raises the MSRV** beyond the project's policy.
- A **feature leg** that passed at baseline now fails and the fix would require changing the crate's public feature contract.
- A dependency type in **your public API** changes in a way that breaks your semver promise and no adapter can preserve it.
- Gates cannot be run (offline registry unavailable, toolchain missing): report `Not run`, do not claim success.

Roll back one step at a time so earlier successful steps are kept. Details: `references/verification-and-rollback.md`.

## Report

For each step report: dependency and version change, lockfile changes (direct and transitive), migration edits, each gate command with `Passed` / `Failed` / `Expected Fail` / `Not run`, `cargo tree -d` before vs after, MSRV impact, and any public API / semver impact.

## Fixtures

`fixtures/` contains offline, dependency-free examples: a breaking major upgrade with an unchanged contract suite (pair A), a workspace diamond duplicate (pair B), and a feature rename/split across the feature matrix (pair C). Run `sh fixtures/verify.sh`. See `fixtures/README.md`.

## Attribution

Inspired by the `dependency-upgrade` skill in [wshobson/agents](https://github.com/wshobson/agents) (`plugins/framework-migration/skills/dependency-upgrade/SKILL.md`, MIT). The Rust/Cargo workflow, guidance, and fixtures here are original and adapted for Cargo manifests, lockfiles, feature unification, and semver.
