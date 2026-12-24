---
name: rust-constraint-gates
description: Turn prose rules, team conventions, and recurring Rust review findings into machine-enforced gates — rustc/Clippy lints in [lints] tables, type-system invariants (newtypes, typestates, sealed traits, private fields), crate and feature boundaries, and executable architecture tests in tests/ — then ratchet them onto existing crates and prove each gate fails on a deliberate violation and passes on clean code.
---

# Rust Constraint Gates

## Overview

A rule that lives only in prose ("no `unwrap` in library code", "ports are never zero", "`domain` must not depend on `http`") is enforced only when someone remembers it. Agents and humans both forget. This skill converts those rules into **gates**: checks that a command runs, that fail with a clear message when the rule is broken, and that cannot be satisfied by code that breaks the rule.

Rust gives you an unusually strong ladder of enforcement. Prefer the highest rung that can express the rule:

| Rung | Mechanism | Enforced by | Bypassable by |
|------|-----------|-------------|---------------|
| 1 | Type system: newtypes, typestates, private fields, sealed traits, `#[must_use]`, `#[non_exhaustive]` | `rustc` on every build | Almost nothing short of changing the type |
| 2 | Compiler & lint gates: `[lints.rust]`, `[lints.clippy]`, `#![forbid(...)]`, `RUSTDOCFLAGS="-D warnings"` | `cargo check` / `cargo clippy` / `cargo doc` | `#[allow]` attributes, lint-level edits, `--cap-lints` |
| 3 | Boundary & dependency gates: visibility, workspace layering, feature matrix, `cargo-deny`, `cargo-semver-checks` | Cargo + optional tools | Manifest edits, re-exports |
| 4 | Executable architecture/contract tests in `tests/` | `cargo test` | Editing or deleting the test |

Use rung 4 only for invariants the compiler cannot express (source-pattern bans, module dependency direction, manifest rules). Every gate must name the exact command that produces its verdict.

## When to Use

- The same review comment keeps coming back ("please don't `unwrap` here", "this should be a newtype").
- A rule exists in `CONTRIBUTING.md`, `AGENTS.md`, a style guide, or review history but nothing checks it.
- A workspace is growing and crate/module boundaries are eroding.
- Before handing a crate to autonomous or unattended agent work, so the bar is enforced by tools rather than memory.
- A user asks to "add lint gates", "enforce our conventions", "lock down the public API", or "make invalid states unrepresentable".

**When NOT to use:**

- Fixing a specific bug (`rust-systematic-debugging`) or restructuring modules (`rust-codebase-architecture`).
- Tidying code without changing what is enforced (`rust-code-simplification`).
- Proving one change is done (`rust-verification-before-completion`); this skill creates the gates that skill runs.
- Throwaway scripts and spikes where the gate costs more than the risk.

## Workflow

### Phase 1: Inventory the rules and the current gates

1. Read `Cargo.toml` (and the workspace root): existing `[lints]` / `[workspace.lints]`, `rust-version`, features, `[workspace] members`.
2. Read crate roots for `#![forbid]`, `#![deny]`, `#![warn]` attributes and any crate-level `#![allow]`.
3. Look for existing gate config: `clippy.toml`, `deny.toml`, CI workflows, `tests/` files that inspect source or manifests.
4. Collect candidate rules from prose docs, review comments, and issue history. Write each as one sentence that a check could falsify.

Do not ask the user for anything you can read.

### Phase 2: Choose the rung and the command

For each rule, pick the highest rung that expresses it, and write down:

- **Rule** — the invariant in one sentence.
- **Gate** — the mechanism (lint name, type, test).
- **Command** — exactly what runs it, e.g. `cargo clippy --workspace --all-targets -- -D warnings`.
- **Stage** — edit loop (`cargo check`), task end (`cargo test`, `cargo clippy`), or CI (feature matrix, optional tools).
- **Baseline** — how many existing violations the gate finds today.

A rule with no command is an aspiration, not a constraint. See [references/rust-gate-catalog.md](references/rust-gate-catalog.md).

### Phase 3: Design type-system gates where possible

If a rule is about valid values or legal sequences of operations, encode it in types instead of linting for it:

- Validated newtypes with private fields (`Port`, `Email`, `NonEmpty`).
- Typestates so operations exist only in the states where they are legal.
- Sealed traits to stop downstream crates adding implementations.
- `#[must_use]` on results that are bugs to ignore; `#[non_exhaustive]` on public enums/structs that will grow.

See [references/type-system-gates.md](references/type-system-gates.md). Type changes to public APIs can be breaking; flag them before applying.

### Phase 4: Ratchet onto existing code

Never turn on a deny-level gate that the current codebase fails, unless the user asked for the cleanup in the same change.

1. **Measure**: run the gate at `warn` and count findings (`cargo clippy -- -W clippy::unwrap_used 2>&1 | grep -c ...`).
2. **Scope**: opt in per module (`#![deny(...)]` on a clean module) or per crate before the whole workspace.
3. **Baseline debt**: keep existing violations allowed with narrow, explained suppressions:
   `#[allow(clippy::unwrap_used, reason = "baseline debt: tracked in ISSUE-123")]` (the `reason` key needs Rust 1.81+).
4. **Hold the line**: new code must not add findings; record the baseline count and fail if it grows.
5. **Graduate**: once the count reaches zero, move `warn` to `deny` in CI, then in the manifest.

See [references/ratchet-and-rollout.md](references/ratchet-and-rollout.md).

### Phase 5: Prove each gate works

A gate that has never been seen to fail is unverified. For every new gate:

1. Run its command on the clean code: it must pass.
2. Introduce a deliberate violation (temporarily, or in a scratch copy): the command must fail **and** the failure must name the rule.
3. Revert the violation and confirm the gate passes again.
4. Confirm the gate also fails when the checker itself errors (bad config, missing tool), rather than silently passing.

The fixtures in [fixtures/](fixtures/README.md) show this pattern for three gate kinds; `sh fixtures/verify.sh` runs it.

### Phase 6: Record and wire the gates

- Record each gate (rule, command, stage, baseline, exceptions with owner and expiry) where the project keeps its conventions, e.g. a `CONSTRAINTS.md` or the contributing guide.
- Put fast gates (`cargo check` with manifest lints) in the edit loop; put `cargo clippy`, `cargo test`, and `cargo doc` at task end; put feature matrices and optional tools in CI.
- Report each gate as `Passed`, `Failed`, or `Not run` (optional tool missing or out of scope). Never report a skipped gate as passed.

## Gate Families

### Compiler and lint gates

```toml
# Cargo.toml (or [workspace.lints.rust] + [lints] workspace = true in members)
[lints.rust]
unsafe_code = "forbid"
missing_docs = "deny"
unused_must_use = "deny"

[lints.clippy]
unwrap_used = "deny"
expect_used = "deny"
dbg_macro = "deny"
todo = "deny"
```

- `forbid` cannot be overridden by `#[allow]`; `deny` can. Use `forbid` for hard policy such as `unsafe_code` in crates that must stay safe.
- `[lints]` tables need Cargo 1.74+. They apply to the crate's own targets, not to dependencies.
- Clippy restriction lints (`unwrap_used`, `expect_used`, `panic`, `dbg_macro`, `todo`) are allow-by-default and noisy if enabled wholesale; enable the few that match real rules.
- `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps` turns broken intra-doc links and rustdoc warnings into failures.
- Clippy-only gates need `cargo clippy` installed; mark them `Not run` if it is missing.

### Type-system gates

Compile-time enforcement that no lint suppression can switch off. Downstream code that tries to bypass them fails with errors such as `E0423` (private tuple-struct field), `E0451` (private field), or `E0277` (sealed supertrait not implemented).

### Boundary and dependency gates

- Keep modules private and expose a facade with `pub use`; use `pub(crate)` for items shared inside a crate but not part of its API.
- In a workspace, encode layering in dependencies: a crate can only use what it depends on, so `domain` simply does not list `http`.
- Feature matrix: check `--no-default-features`, `--all-features`, and each feature alone; `cargo-hack --feature-powerset` automates this (optional).
- Optional ecosystem tools, only when installed: `cargo deny check` (licences, advisories, bans, duplicate versions), `cargo semver-checks` (public API breaks), `cargo msrv` (declared `rust-version`), `cargo hack`.

### Executable architecture and contract tests

Plain `#[test]` functions in `tests/` that read `src/`, `Cargo.toml`, or workspace metadata via `env!("CARGO_MANIFEST_DIR")` and assert structural rules: no `.unwrap()`/`.expect(`/`dbg!(`/`todo!(` in production code, no forbidden `use crate::` edges between modules, no unexpected dependencies in the manifest. No extra dependencies are needed. See [references/architecture-tests.md](references/architecture-tests.md).

## Guarding the Gates

Gates are only as strong as the review of changes to them. Treat these diff changes as findings that need an explicit reason:

- A lint level lowered (`deny` to `warn`/`allow`), or a lint removed from `[lints]`.
- New `#[allow(...)]` or `#![allow(...)]` without a `reason` or tracking reference.
- `#[cfg(...)]` or feature flags that exclude a gate's test.
- An architecture test deleted, `#[ignore]`d, or with assertions removed.
- A type-system gate weakened: a field made `pub`, a seal removed, a validating constructor bypassed by a new public constructor.

Tightening a gate is routine; loosening one is a decision.

## Anti-Patterns

- Enabling every Clippy restriction lint at once, producing hundreds of low-signal warnings that get blanket-allowed.
- Turning on a deny gate that fails on existing code, then adding crate-wide `#![allow]` to get green.
- Writing a custom checker when a lint, type, or Cargo mechanism already expresses the rule.
- Architecture tests that grep naively and flag comments, string literals, or `#[cfg(test)]` modules, training people to ignore them.
- Gates that only run on one developer's machine, or only when an optional tool happens to be installed, with no `Not run` reporting.
- Recording a gate without the command that checks it.
- Changing public types to add a gate without noting the semver impact.

## Done Criteria

- [ ] Every adopted rule has a gate, a command, and a stage.
- [ ] Each gate passes on current code, or its baseline debt is recorded with scoped, explained suppressions.
- [ ] Each gate was shown to fail on a deliberate violation with a message naming the rule.
- [ ] No gate was weakened to make the change pass.
- [ ] Optional tools that were unavailable are reported as `Not run`.

## References

- [references/rust-gate-catalog.md](references/rust-gate-catalog.md) — compiler, lint, rustdoc, boundary, and optional ecosystem gates with commands.
- [references/type-system-gates.md](references/type-system-gates.md) — newtypes, typestates, sealed traits, `#[must_use]`, `#[non_exhaustive]`.
- [references/architecture-tests.md](references/architecture-tests.md) — executable invariant tests in `tests/`.
- [references/ratchet-and-rollout.md](references/ratchet-and-rollout.md) — adopting gates on existing code without breaking everything, and avoiding noisy gates.
- [fixtures/README.md](fixtures/README.md) — passing/failing fixture pairs for lint, type-system, and architecture-test gates.

## Attribution

Inspired by `skills/constraint-driven-development/SKILL.md` in [`addyosmani/agent-skills`](https://github.com/addyosmani/agent-skills) (MIT licence, `Copyright (c) 2025 Addy Osmani`). The ideas of a written, mechanically checkable quality bar, ratchets that hold today's baseline, staged placement of checks, and guarding the bar against being weakened come from that skill. All Rust- and Cargo-specific gate guidance, reference documents, and fixtures here were written for this skill.
