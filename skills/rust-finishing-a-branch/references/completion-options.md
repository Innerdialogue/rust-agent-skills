# Completion Options

Present the menu only when the pre-handoff Cargo gate is green on the final tree and hygiene findings are fixed or explicitly accepted.

## Menu

```
Branch <name> passed the pre-handoff Cargo gate on <commit>. What would you like to do?

1. Merge back to <base-branch> locally
2. Push and open a Pull Request (with the Cargo evidence summary)
3. Keep the branch as-is (I'll handle it later)
4. Discard the work (requires typing 'discard' to confirm)

Which option?
```

Detached HEAD: offer only options 2 and 3. Wait for the answer. Never choose for the owner, and never suggest discarding.

## Option 1: Merge locally

1. Confirm the base branch.
2. `git checkout <base-branch>` and `git merge <feature-branch>` (from the main checkout, not inside the linked worktree being removed).
3. Re-run the full pre-handoff Cargo gate on the merged result. The base branch may have changed since the branch forked, so a green branch gate does not prove a green merge.
4. If the merged gate fails: stop, leave the branch and worktree in place, and investigate.
5. If it passes: clean up the worktree safely, then `git branch -d <feature-branch>`.

## Option 2: Push and open a PR

1. `git push -u origin <feature-branch>` (from detached HEAD: `git push origin HEAD:refs/heads/<new-branch>`).
2. If the push is rejected, the remote has moved. Report it and investigate. Never force-push unless the owner explicitly requests it.
3. Open the PR against the base branch with the forge's tooling, following any PR template.
4. Include the Cargo evidence summary (see `pre-handoff-cargo-gate.md`) and any deferred items or accepted hygiene exceptions.
5. Keep the worktree; review feedback is handled there.

Pushing and opening a PR are externally visible. Do them only when the owner chose option 2.

## Option 3: Keep as-is

Report "Keeping branch <name>. Worktree preserved at <path>." Do not touch the branch, commits, or worktree.

## Option 4: Discard (explicit request, typed confirmation)

```
This will permanently delete:
- Branch <name>
- All commits: <commit list>
- Worktree at <path>
- Never-committed files in the worktree: <file list or "none">

Type 'discard' to confirm.
```

Only the exact typed word `discard` confirms. Anything else, or no answer, means keep everything. After confirmation, clean up the worktree safely and run `git branch -D <feature-branch>`.

## Cleanup rules

- Remove a linked worktree only after a successful local merge or a confirmed discard, only if it was created for this work, and only from outside it.
- `git worktree remove` refusing because of modified or untracked files means those files exist nowhere else. Leave them and ask; never add `--force`, and never `git clean` or `rm` them first.
- Leave host-managed workspaces in place.

## Common Rust-specific mistakes

| Mistake | Why it fails |
|---------|--------------|
| "Plain `cargo test` passed, so the branch is ready" | Default features hide `--no-default-features` breaks and feature-combination failures. |
| "`cargo doc` succeeded" | Without `RUSTDOCFLAGS="-D warnings"`, broken intra-doc links are only warnings. |
| "The tests passed before I fixed the docs" | Any later edit makes the gate stale. |
| "It builds here, so the path override is fine" | Local `path`/`[patch]` overrides do not exist for CI or downstream users. |
| "The ignored test was ignored before" | An unexplained `#[ignore]` hides coverage; it needs a reason or a fix. |
| "The merge is trivial, skip the merged gate" | Base-branch changes can break the merged result. |
