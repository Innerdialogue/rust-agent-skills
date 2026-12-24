---
name: rust-finishing-a-branch
description: Finish a Rust/Cargo development branch cleanly before merge or PR handoff — run a fresh pre-handoff Cargo gate (check --all-targets, test across default/--no-default-features/--all-features/--doc legs, rustdoc with -D warnings, plus clippy, fmt, cargo-semver-checks and cargo-msrv when installed), audit the diff for Cargo and Git hygiene problems (Cargo.lock policy, dbg!/todo!/unimplemented!/#[ignore]/println! leftovers, stray path or [patch] overrides, untracked target/ or scratch files, rust-version/edition/metadata), then present a four-option completion menu (merge locally, push and open a PR with a Cargo evidence summary, keep as-is, or discard only after typed confirmation) without force-pushing or merging on a red or stale gate.
---

# Rust: Finishing a Branch

## Overview

A Rust branch is finished when the **exact tree you are about to integrate** passes the full Cargo gate, the diff contains nothing that belongs only to development, and the person who owns the branch has chosen how it lands. Plain `cargo test` on default features is not that gate: it hides `--no-default-features` build breaks, feature-combination failures, failing doctests in some legs, and rustdoc warnings.

**Core principle:** fresh Cargo gate on the final tree → diff and manifest hygiene → confirm base branch → present options → execute the chosen option → clean up safely.

## When to Use

- Implementation is complete and you are about to hand a Rust branch off for merge or review.
- Someone asks "is this branch ready?", "can we merge?", "open the PR", or "clean up the branch".
- Before a release branch or workspace-wide merge where feature flags, MSRV, or public API matter.

**When NOT to use:** the work is still in progress, tests are failing for a known reason you are still fixing, or the task is only to review someone else's code.

## Step 1: Run the Pre-Handoff Cargo Gate

Run every required command on the final tree, after the last edit. Record each command and its result as Passed, Failed, SKIP, or Not run.

```sh
cargo check --all-targets                      # lib, bins, tests, examples, benches compile
cargo test                                     # default features, includes doctests
cargo test --no-default-features               # catches items accidentally gated behind a default feature
cargo test --all-features                      # catches feature-combination breaks
cargo test --doc                               # doctests explicitly (also covered by cargo test)
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps  # broken intra-doc links, bad doc code
```

In a workspace add `--workspace` to each command. For crates with many features, add the project's supported combinations (for example each feature alone with `--no-default-features --features <f>`).

Optional, only when installed (report `Not run` when missing):

```sh
cargo fmt --all --check
cargo clippy --all-targets --all-features -- -D warnings
cargo semver-checks                            # library crates: public API breaks vs the last release
cargo msrv verify                              # when rust-version is declared
```

If any required command fails, stop. Report the failures and do not present the completion menu until the gate is green on the tree that will be integrated. A green run from earlier in the session does not count.

Details: `references/pre-handoff-cargo-gate.md`.

## Step 2: Audit Cargo and Git Diff Hygiene

Inspect `git status --porcelain -uall` and `git diff <base>...HEAD` (plus untracked files) for:

- **`Cargo.lock` policy:** library crates usually do not commit `Cargo.lock`; binaries, applications, and most workspaces that ship executables do. Follow what the repository already does; flag a newly added or newly removed lock file.
- **Debug and placeholder leftovers:** `dbg!(`, `todo!(`, `unimplemented!(`, stray `println!`/`eprintln!` debug prints, `#[ignore]` without a reason, commented-out test blocks.
- **Local dependency overrides:** `path = "..."` dependencies or `[patch]` / `[replace]` tables added for local debugging. These build on the author's machine and fail or differ for everyone else.
- **Untracked build or scratch files:** `target/`, `*.orig`, `*.rej`, profiling output, editor backups, temporary scripts.
- **Manifest metadata:** `edition`, `rust-version` (MSRV), `version`, `license`, `repository`, and feature declarations are intentional and consistent across workspace members.

Never delete untracked files to "clean up" without the owner's explicit decision about those specific files. List them and ask.

Details: `references/diff-hygiene.md`.

## Step 3: Detect the Environment and Base Branch

```sh
git rev-parse --git-dir
git rev-parse --git-common-dir
git rev-parse --show-toplevel
```

If the two git dirs differ, the branch lives in a linked worktree. List files that exist only there with `git status --porcelain -uall`; they are never-committed and must not be deleted without a decision.

The base branch is the branch this work forked from. If it is not stated, ask: "This branch split from <best guess> — is that correct?"

## Step 4: Present the Completion Options

Only after the gate is green and hygiene findings are fixed or explicitly accepted:

```
Branch <name> passed the pre-handoff Cargo gate on <commit>. What would you like to do?

1. Merge back to <base-branch> locally
2. Push and open a Pull Request (with the Cargo evidence summary)
3. Keep the branch as-is (I'll handle it later)
4. Discard the work (requires typing 'discard' to confirm)

Which option?
```

On a detached HEAD, offer only options 2 and 3. Wait for the answer; the integration decision belongs to the owner. Do not suggest discarding.

## Step 5: Execute the Choice

- **Option 1 — Merge locally:** check out the confirmed base branch, merge, then **re-run the Step 1 gate on the merged result**. If it fails, stop, leave branch and worktree in place, and investigate; the merge is local and recoverable. Only after a green merged result, clean up (Step 6) and `git branch -d <feature-branch>`.
- **Option 2 — Push and open a PR:** `git push -u origin <feature-branch>`. If the push is rejected, the remote moved: investigate and report. **Never force-push** unless the owner explicitly asks for it. Open the PR against the base branch with the Cargo evidence summary (commands, results, toolchain, feature legs, Not run items, accepted hygiene exceptions). Keep the worktree for review feedback.
- **Option 3 — Keep as-is:** report "Keeping branch <name>. Worktree preserved at <path>." Change nothing.
- **Option 4 — Discard:** only on an explicit request to discard. List the branch, its commits, and the worktree, then ask the owner to type `discard`. Only that exact word authorizes deletion. Then clean up (Step 6) and `git branch -D <feature-branch>`.

Details, including the evidence summary template: `references/completion-options.md`.

## Step 6: Clean Up Safely

Runs only after Option 1 succeeds on the merged result, or after a confirmed discard. Options 2 and 3 keep the worktree.

- Normal checkout: nothing to remove.
- Linked worktree created for this work: remove it with `git worktree remove <path>` only if `git status --porcelain -uall` in it prints nothing. If removal is refused, the worktree holds never-committed files; leave everything and ask what to do with them. Never use `--force`, `git clean`, or `rm` to get past the refusal.
- Worktrees owned by the host environment: leave them in place.
- Temporary artifacts you created for verification (scratch target dirs, copied fixtures) may be removed; anything else is not yours to delete.

## Stop Triggers

Stop and report instead of continuing when:

- Any required gate command fails, or the last gate ran before the latest edit (stale gate).
- The merged result fails the gate.
- The diff still contains debug leftovers, local `path`/`[patch]` overrides, or an unexplained `Cargo.lock` change that the owner has not accepted.
- The base branch is unconfirmed.
- A push is rejected or would need a force-push.
- Cleanup would delete never-committed files.

## Reporting

List every command run with Passed, Failed, SKIP, or Not run, the toolchain version, the commit the gate ran on, hygiene findings and how they were resolved, the option chosen, and anything left for the owner to decide. Never claim a check ran if it did not.

## Fixtures

`fixtures/` contains three passing/failing pairs: debug and leftover hygiene, a feature-matrix break hidden by plain `cargo test`, and a manifest plus rustdoc pre-handoff trap. Run `sh fixtures/verify.sh`. See `fixtures/README.md`.

## Attribution

Inspired by `skills/finishing-a-development-branch/SKILL.md` in [obra/superpowers](https://github.com/obra/superpowers) (MIT License, `Copyright (c) 2025 Jesse Vincent`): the flow of verifying tests before offering integration options, the structured completion menu, the typed `discard` confirmation, the rule against force-pushing, and the careful handling of never-committed files during worktree cleanup. The Rust-specific Cargo gate, feature-matrix legs, rustdoc and manifest hygiene checks, evidence summary, and the fixtures here are original.
