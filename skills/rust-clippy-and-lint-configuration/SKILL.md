---
name: rust-clippy-and-lint-configuration
description: "Use when configuring Rust compiler and Clippy lints — declaring [lints.rust] and [lints.clippy] in Cargo.toml (Rust 1.74+), inheriting [workspace.lints] with [lints] workspace = true, ordering lint groups with priority (e.g. pedantic at priority = -1), enabling pedantic/nursery/restriction selectively, preferring #[expect(lint, reason = ...)] (Rust 1.81+) over blind #[allow(...)], tuning clippy.toml (msrv, thresholds), keeping #![deny(warnings)] out of library source in favour of CI -D warnings, and ratcheting lints onto existing crates."
---

# Rust Clippy and Lint Configuration

## Overview

Lints catch bugs, API mistakes, and style drift, but only if they are configured where the whole team and CI see them, at levels that people do not learn to ignore. Cargo manifests can declare lints directly (Rust 1.74+), workspaces can share one lint policy, and `#[expect]` (Rust 1.81+) makes suppressions self-cleaning.

This skill covers declaring lint policy in `Cargo.toml`, choosing lint groups carefully, suppressing lints precisely, configuring `clippy.toml`, and introducing stricter lints into existing code without drowning reviewers.

For CI job layout that runs these checks, see `rust-github-actions-ci`. For workspace inheritance generally, see `rust-workspace-layout`.

## When to Use (and When Not To)

**Use when:**

- Adding or changing lint configuration for a crate or workspace.
- Moving lint settings from crate attributes or CI flags into manifests.
- Existing code has many `#[allow(...)]` attributes and suppressions are hard to audit.
- Introducing `pedantic` or other groups, or cleaning up lint noise.
- CI and local builds disagree about warnings.

**When NOT to use:**

- Formatting: use `rustfmt` and `rustfmt.toml`.
- Fixing a single compiler error (use `rust-compiler-fix`).

## Core Rules

1. **Declare lints in `Cargo.toml`** under `[lints.rust]` and `[lints.clippy]` rather than scattering `#![warn(...)]` attributes, so policy is visible and consistent.
2. **In workspaces, define `[workspace.lints]` once** and opt members in with `[lints] workspace = true`. A member cannot mix inherited and local lint tables.
3. **Give lint groups lower priority than individual lints** (`priority = -1`) so specific overrides win regardless of table order.
4. **Enable `pedantic` selectively**: turn the group on at `warn`, then `allow` the noisy lints you reject deliberately.
5. **Never enable the whole `restriction` group.** It contains mutually opposing lints (e.g. encouraging and discouraging the same construct). Pick individual restriction lints.
6. **Treat `nursery` as experimental**: opt in to individual nursery lints you have evaluated.
7. **Prefer `#[expect(lint, reason = "...")]`** (Rust 1.81+) for intentional suppressions; it warns when the lint no longer fires, so stale suppressions get removed.
8. **Scope suppressions narrowly**: item or expression level, never crate-wide `#![allow(...)]` without a written reason.
9. **Do not put `#![deny(warnings)]` in library source.** It breaks downstream builds on newer compilers that add warnings. Enforce cleanliness in CI with `cargo clippy --all-targets -- -D warnings` or `RUSTFLAGS="-D warnings"`.
10. **Ratchet lints onto existing crates**: start with warnings, fix or baseline existing findings, then raise to deny in CI.

## Workflow

### Phase 1: Inventory current configuration

- Find crate-level attributes: `#![warn(...)]`, `#![deny(...)]`, `#![allow(...)]`, `#![forbid(...)]`.
- Find `clippy.toml` / `.clippy.toml` files.
- Find CI commands: `cargo clippy` flags, `RUSTFLAGS`, `RUSTDOCFLAGS`.
- Note `rust-version` (MSRV) and the lint configuration features it supports: manifest lints need Cargo 1.74+, `#[expect]` needs Rust 1.81+.

### Phase 2: Move policy into the manifest

**Before: policy hidden in source and CI**

```rust
// src/lib.rs
#![deny(warnings)]
#![warn(clippy::all)]
#![allow(dead_code)]
```

**After: single crate**

```toml
# Cargo.toml
[package]
name = "acme-core"
version = "0.3.0"
edition = "2021"
rust-version = "1.81"

[lints.rust]
unsafe_op_in_unsafe_fn = "warn"
missing_docs = "warn"
unused_qualifications = "warn"

[lints.clippy]
pedantic = { level = "warn", priority = -1 }
module_name_repetitions = "allow"
missing_errors_doc = "allow"
dbg_macro = "warn"
todo = "warn"
unwrap_used = "warn"
```

**After: workspace**

```toml
# Cargo.toml (workspace root)
[workspace]
members = ["crates/*"]
resolver = "2"

[workspace.lints.rust]
unsafe_op_in_unsafe_fn = "warn"
missing_docs = "warn"

[workspace.lints.clippy]
pedantic = { level = "warn", priority = -1 }
module_name_repetitions = "allow"
dbg_macro = "warn"
```

```toml
# crates/acme-core/Cargo.toml
[lints]
workspace = true
```

Lint levels: `allow`, `warn`, `deny`, `forbid`. `forbid` cannot be overridden by `#[allow]` in code; use it only for rules that must never be suppressed (for example `unsafe_code` in a crate that must stay safe).

### Phase 3: Order groups and overrides with priority

Within a manifest table, lints are applied in priority order; higher priority wins. Default priority is 0.

```toml
[lints.clippy]
# Group first in effect, even if listed later: lower priority.
all = { level = "warn", priority = -2 }
pedantic = { level = "warn", priority = -1 }
# Individual overrides at default priority 0 win over both groups.
cast_possible_truncation = "allow"
needless_pass_by_value = "allow"
```

Without `priority`, Cargo applies entries in an unspecified order relative to groups, and an override may or may not take effect. Always set explicit priorities when combining groups and individual lints.

### Phase 4: Choose groups deliberately

| Group | Default level | Guidance |
|-------|---------------|----------|
| `correctness` | deny | Keep; real bugs |
| `suspicious` | warn | Keep |
| `style` | warn | Keep |
| `complexity` | warn | Keep |
| `perf` | warn | Keep |
| `pedantic` | allow | Enable at warn for libraries that value polish; allow noisy members |
| `nursery` | allow | Individual lints only, after evaluation |
| `restriction` | allow | Individual lints only; never the whole group |
| `cargo` | allow | Useful for manifests: `cargo_common_metadata`, etc. |

Common `pedantic` lints teams allow: `module_name_repetitions`, `missing_errors_doc`, `missing_panics_doc`, `must_use_candidate`. Decide per project and record the reason in a comment in `Cargo.toml`.

Useful individual `restriction` lints: `unwrap_used`, `expect_used`, `dbg_macro`, `todo`, `unimplemented`, `print_stdout`, `exit`. Enable them at `warn` and allow them in tests if needed.

### Phase 5: Suppress precisely

**Before: blind allow that silently outlives its reason**

```rust
#[allow(dead_code)] // example only
#[allow(clippy::too_many_arguments)]
fn connect(host: &str, port: u16, tls: bool, retries: u8, timeout_ms: u64, user: &str, pass: &str) {
    let _ = (host, port, tls, retries, timeout_ms, user, pass);
}
```

**After: expect with reason, narrow scope**

```rust
#[allow(dead_code)] // example only
#[expect(
    clippy::too_many_arguments,
    reason = "FFI shim mirrors the C signature; replaced by Config in 0.4"
)]
fn connect(host: &str, port: u16, tls: bool, retries: u8, timeout_ms: u64, user: &str, pass: &str) {
    let _ = (host, port, tls, retries, timeout_ms, user, pass);
}

```

- If `connect` is later refactored to take fewer arguments, `#[expect]` emits `unfulfilled_lint_expectations`, prompting removal.
- Use `#[allow]` only when the lint fires conditionally (e.g. only on some targets or feature combinations) and `#[expect]` would be unfulfilled in others.
- For MSRV below 1.81, `#[expect]` is unavailable; use `#[allow]` with a comment.

### Phase 6: Configure clippy.toml

```toml
# clippy.toml (workspace root or crate root)
msrv = "1.81"                          # or rely on rust-version in Cargo.toml
too-many-arguments-threshold = 8
type-complexity-threshold = 300
allow-unwrap-in-tests = true
allow-expect-in-tests = true
```

- Clippy reads `clippy.toml` or `.clippy.toml` from the package directory or parents.
- Clippy uses `package.rust-version` as MSRV when `msrv` is not set in `clippy.toml`; set one source of truth.
- Keep thresholds consistent across workspace members by placing one file at the workspace root.

### Phase 7: Enforce in CI, not in source

```sh
cargo fmt --all --check
cargo clippy --workspace --all-targets --all-features -- -D warnings
RUSTDOCFLAGS="-D warnings" cargo doc --workspace --no-deps
```

- `-D warnings` in CI makes warnings fail the build without affecting downstream users who compile your published crate with newer compilers.
- `--all-targets` includes tests, benches, and examples.
- Run Clippy on the MSRV toolchain too if MSRV-specific lints matter.

### Phase 8: Ratchet lints onto existing crates

1. Add the new lint or group at `warn`.
2. Count findings: `cargo clippy --all-targets 2>&1 | grep -c '^warning'`.
3. Fix findings in focused commits, grouped by lint.
4. For findings that are intentional, add `#[expect(..., reason = "...")]`.
5. When the count is zero, enforce with CI `-D warnings` or raise the lint to `deny` in the manifest if the project wants local enforcement without breaking consumers (manifest `deny` applies to your builds; it still affects anyone building your crate from source, so prefer CI flags for published libraries).
6. Repeat for the next lint.

## Common Anti-patterns

| Anti-pattern | Why it hurts | Do instead |
|--------------|--------------|------------|
| `#![deny(warnings)]` in `lib.rs` | New compiler warnings break downstream builds | CI `-D warnings` |
| `restriction = "warn"` as a group | Conflicting lints, massive noise | Individual restriction lints |
| `pedantic` enabled with no review of noise | Developers ignore all warnings | Allow specific noisy lints with reasons |
| Group and overrides without `priority` | Overrides may not apply | `priority = -1` on groups |
| Crate-wide `#![allow(clippy::...)]` | Hides real issues everywhere | Narrow `#[expect]` at the item |
| `#[allow]` without reason | Nobody knows why; never removed | `#[expect(..., reason = "...")]` |
| Lint policy only in CI flags | Local builds differ from CI | Manifest lints + CI enforcement |
| Member defines `[lints]` and inherits | Cargo error | Either inherit or define locally |
| Different `clippy.toml` per member | Inconsistent thresholds | One workspace-root file |

## Stop Rules

Stop and report (or ask) when:

- Raising lint levels would require large unrelated refactors: propose a ratchet plan instead of mixing it into the current change.
- The project's MSRV is below 1.74 (manifest lints) or 1.81 (`#[expect]`) and the requested configuration depends on those features.
- A lint policy decision (e.g. forbidding `unwrap_used` in production code) is a team convention not yet agreed.
- Clippy is not installed or cannot run: report lint results as `Not run`.
- Suppressing a correctness lint is requested: explain the risk before doing it.

## References

- [`references/lint-configuration-reference.md`](references/lint-configuration-reference.md) — manifest syntax, levels, priority rules, group table, `clippy.toml` keys, version requirements.
- [`references/lint-ratchet-and-suppression.md`](references/lint-ratchet-and-suppression.md) — ratchet procedure, `#[expect]` vs `#[allow]` decision table, CI commands, review checklist.
