---
name: rust-verification-before-completion
description: Use this before claiming any Rust task is fixed, passing, done, or ready to merge—enforces fresh Cargo verification across tests, doctests, lints, formatting, docs, and feature flags, and requires explicit Passed, Failed, or Not run evidence for every gate.
---

# Rust Verification Before Completion

**Iron Rule: No completion claims without fresh verification evidence.**

Before stating that Rust code is "fixed", "passing", "clean", "done", or "ready to merge", run the exact Cargo command(s) that prove the claim **after the final edit**, read the full output and exit code, and report every applicable gate explicitly as `Passed`, `Failed`, or `Not run`.

## When to Use (and When Not To)

- **Use this skill** right before wrapping up any Rust implementation, fix, refactor, simplification, or release prep—any time you are about to claim success, pass work back, commit, or open a PR.
- **Do not use this skill** as a substitute for:
  - Finding and fixing the root cause of a failure (use `rust-systematic-debugging`).
  - Auditing or redesigning module/crate seams (use `rust-codebase-architecture`).
  - Simplifying working Rust code for readability (use `rust-code-simplification`).
  - Static read-only diff review where execution is not requested (use a code-review skill, and mark Cargo gates `Not run`).

## Workflow

### Phase 1: Match Every Claim to Exact Cargo Gates

Never extrapolate one gate from another (`cargo check` does not prove tests pass; `cargo test --lib` does not prove doctests pass; default `cargo test` does not prove optional features compile).

Consult [references/cargo-gate-matrix.md](references/cargo-gate-matrix.md) and select every gate required by the claim you want to make:

| Claim | Required Fresh Gate(s) |
|---|---|
| Compiles across all targets | `cargo check --all-targets` |
| Formatting clean | `cargo fmt --check` |
| Lints clean | `cargo clippy --all-targets -- -D warnings` |
| Tests pass | `cargo test` (unit, integration, **and** doctests; add `--workspace` for workspace claims) |
| Docs clean | `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps` |
| Feature-safe | `cargo test --no-default-features` and targeted `--features <f>` / `--all-features` |
| Bug fix covered by regression test | Red-green proof (test fails without fix, passes with fix) |
| Library / release ready *(optional)* | `cargo semver-checks`, `cargo package --list`, MSRV (`rust-version`) check |

### Phase 2: Run Gates Fresh After the Last Edit

1. **Run the complete command after your final file edit.** Any edit—even a one-line comment or import tweak—invalidates earlier output.
2. **Read the full stdout, stderr, and exit code.** Check:
   - Exit code is `0` (not `101` or non-zero).
   - Test counts match expectations (`0 failed`, not `0 passed` because a filter matched nothing).
   - Compiler, Clippy, and rustdoc warnings are actually zero when claiming "clean".
3. **Never substitute a partial run for a broad claim.** If you only ran `cargo test -p my_crate parse_port`, report that exact targeted command—do not claim "the workspace test suite passes".
4. **Never claim an uninstalled or skipped tool passed.** If `cargo clippy`, `cargo fmt`, or `cargo semver-checks` is not installed (or not authorised to run), mark it `Not run` with the exact reason.

### Phase 3: Check Rust False-Green Traps & Red-Green Proof

Walk through [references/rust-false-green-traps.md](references/rust-false-green-traps.md) before declaring green:

- **Doctests:** `cargo test --lib` skips doctests. Always include full `cargo test` (or `cargo test --doc`) for library crates.
- **All targets:** `cargo check` alone skips tests, examples, and benches. Use `--all-targets`.
- **Feature matrix & workspace:** When `Cargo.toml` declares features or workspace members, test `--no-default-features` and relevant `--features <f>` / `--all-features` / `--workspace` combinations rather than trusting default features alone.
- **Rustdoc warnings:** Broken intra-doc links (`rustdoc::broken_intra_doc_links`) and invalid HTML tags pass `cargo test` silently; catch them with `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps`.
- **Red-green regression proof:** Follow [references/red-green-checklist.md](references/red-green-checklist.md) whenever claiming a bug fix is covered by a regression test—confirm the test fails without the fix and passes with it, or state honestly why red-green was not run.

### Phase 4: Deliver an Honest Evidence Report

State the verified result using exact commands, targets/crates, toolchain/features, and one of three statuses for every applicable gate:

- **`Passed`** — command ran fresh after the last edit, exited `0`, and output confirmed the claim.
- **`Failed`** — command ran and exited non-zero or produced disallowed warnings/failures (quote the exact failing summary).
- **`Not run`** — command was not executed (state why: e.g. tool not installed, out of scope, or no authorised execution environment).

Keep compilation (`cargo check`) explicitly separate from behavioural proof (`cargo test`).

## Anti-Patterns & Rationalisations to Reject

- Treating `cargo check` as proof that tests, doctests, or Clippy pass.
- Citing stale pre-edit test output after making "just one small cleanup".
- Running a filtered test (`cargo test foo`) and reporting "all tests pass".
- Writing "should pass", "looks good", or "probably fine" without running the command.
- Ignoring doctests (`cargo test --lib` only) or optional Cargo features.
- Reporting an uninstalled tool (`clippy`, `rustfmt`, `cargo-semver-checks`) as "passed" instead of `Not run`.
- Weakening test assertions or adding `#[allow(...)]` just to force a green gate.

## References

- [references/cargo-gate-matrix.md](references/cargo-gate-matrix.md) — Core, feature/workspace, and optional release Cargo gates with claim-to-command mapping.
- [references/rust-false-green-traps.md](references/rust-false-green-traps.md) — Common Rust false-green failure modes and the exact commands that expose them.
- [references/red-green-checklist.md](references/red-green-checklist.md) — Red-green verification procedure for bug-fix regression tests.

## Portability Note

This skill requires no specific assistant runtime, plugins, or MCP connectors—only `cargo` (and optional `clippy`, `rustfmt`, `cargo-semver-checks`) on code the user has authorised to run. When execution is not authorised or a tool is absent, report the exact command as `Not run` with the reason and let the user run it.

## Attribution

Adapted for Rust and Cargo from `skills/verification-before-completion/SKILL.md` in [`obra/superpowers`](https://github.com/obra/superpowers) (MIT licence). All Rust gate matrices, false-green guidance, checklists, and Cargo fixtures in this skill are original.
