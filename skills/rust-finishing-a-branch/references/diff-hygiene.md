# Cargo and Git Diff Hygiene

Run these checks on `git status --porcelain -uall` and `git diff <base>...HEAD`. Report each finding with file and line.

## Cargo.lock policy

| Project kind | Usual policy | Flag when |
|--------------|--------------|-----------|
| Published library crate | `Cargo.lock` not committed | The branch adds a lock file the repository did not track, or removes one it did. |
| Binary / application | `Cargo.lock` committed | The lock file is missing, untracked, or changed without a dependency change. |
| Workspace | Follow the repository's existing choice | Members disagree, or the lock file changed unexpectedly. |

The policy is a convention, not a Cargo rule. Match what the repository already does and ask if it is unclear.

## Debug and placeholder leftovers

Search the diff and working tree:

```sh
git diff <base>...HEAD -- '*.rs' | grep -nE '^\+.*(\bdbg!\(|\btodo!\(|\bunimplemented!\()'
git diff <base>...HEAD -- '*.rs' | grep -nE '^\+.*\b(println|eprintln)!\('
grep -rnE '#\[ignore\]' --include='*.rs' .
```

- `dbg!` prints to stderr and is meant for temporary debugging.
- `todo!` and `unimplemented!` panic at run time; they compile, so only a scan or a test that reaches them finds them.
- `#[ignore]` silently skips a test. An ignored test with a reason (`#[ignore = "needs network"]`) can be legitimate; an unexplained one needs a decision.
- `println!`/`eprintln!` are fine in CLI output paths but are leftovers inside library code or tests.

Fixture pair A includes a dependency-free integration test, `tests/branch_hygiene.rs`, that scans `src/` and `tests/` for these leftovers (except `println!`, which needs judgement).

## Local dependency overrides

```sh
grep -nE '^\s*path\s*=|path\s*=\s*"' Cargo.toml */Cargo.toml
grep -nE '^\[(patch|replace)' Cargo.toml
```

A `path` dependency on another workspace member is normal. A `path` dependency or `[patch]` pointing at a local checkout outside the repository, or a vendored copy added while debugging, is not: it builds locally and breaks or differs for CI and downstream users. Check `.cargo/config.toml` for local `paths` overrides too.

Fixture pair C includes `tests/manifest_hygiene.rs`, enabled with `--features branch-hygiene`, that flags local path dependencies and `[patch]`/`[replace]` tables.

## Untracked build and scratch files

- `target/` should be ignored; if it shows in `git status`, fix `.gitignore` rather than committing it.
- `*.orig`, `*.rej`, `perf.data*`, `flamegraph.svg`, editor backups, and temporary scripts are findings.
- List untracked files for the owner. Do not delete them yourself.

## Manifest metadata

- `edition` and `rust-version` changed only intentionally, and consistently across workspace members.
- `version` bumped when the project expects it for the change.
- New features declared in `[features]` and documented; `cargo check` warns about unexpected `cfg` values only with the `unexpected_cfgs` lint, so review feature names by hand.
- `publish`, `license`, and `repository` unchanged unless the branch intends to change them.
