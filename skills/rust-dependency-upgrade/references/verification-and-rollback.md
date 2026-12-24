# Verification Gates and Rollback

## Baseline

Run and record before any change:

```sh
cargo check --workspace --all-targets
cargo test --workspace
cargo test --workspace --no-default-features
cargo test --workspace --all-features
RUSTDOCFLAGS="-D warnings" cargo doc --workspace --no-deps
cargo tree -d
```

A gate that already fails at baseline is recorded as a pre-existing failure, not attributed to the upgrade.

## Gates after every step

| Gate | Catches |
|------|---------|
| `cargo check --workspace --all-targets` | Removed/renamed APIs, signature changes, duplicate-version type mismatches, including tests, benches, examples |
| `cargo test --workspace` | Behaviour changes under default features |
| `cargo test --workspace --no-default-features` | Code that relied on default features now missing |
| `cargo test --workspace --all-features` | Optional code paths, feature conflicts |
| `cargo test --workspace --features <f>` | Each public feature individually |
| `RUSTDOCFLAGS="-D warnings" cargo doc --workspace --no-deps` | Broken intra-doc links after renames/removals |
| `cargo tree -d` | New duplicate versions (compare output to baseline; exit code is 0 regardless) |
| `cargo check --locked` / `--frozen` (CI, when a lockfile is committed) | Lockfile drift |

Single-crate projects: omit `--workspace`. Libraries with target-specific dependencies: also check relevant `--target` triples.

## Optional ecosystem gates (only when installed)

Check availability with `cargo <tool> --version` or `command -v cargo-<tool>`. If missing, report `Not run`; do not install tools without permission.

| Command | Purpose |
|---------|---------|
| `cargo audit` | RustSec advisories (needs advisory DB; may need network) |
| `cargo deny check advisories bans licenses sources` | Policy including duplicate versions (`bans.multiple-versions`) |
| `cargo outdated --workspace` | Remaining upgrades |
| `cargo semver-checks` | Public API compatibility of your library |
| `cargo hack --feature-powerset --workspace test` | Exhaustive feature matrix |
| `cargo msrv verify` | MSRV |
| `cargo clippy --workspace --all-targets -- -D warnings` | New warnings, deprecations |
| `cargo fmt --all --check` | Formatting of migrated code |

## Stop / rollback criteria

Stop and roll back the current step if any of these hold:

1. **Cascading breaks:** fixing the upgrade requires changing unrelated dependency families, public APIs, or many crates outside the step's scope.
2. **Duplicate incompatible types:** `cargo tree -d` shows a new duplicate and rustc reports `two different versions of crate ... are being used`, and unification requires upstream releases that do not exist or majors you cannot move yet.
3. **MSRV regression:** the new version needs a newer compiler than policy allows.
4. **Feature contract break:** a feature matrix leg fails and restoring it would change your crate's public features.
5. **Public API / semver break** from a public dependency that cannot be adapted.
6. **Unverifiable:** required gates cannot run; report `Not run`.

## How to roll back

- Restore the previous `Cargo.toml` (and member manifests) and `Cargo.lock` for that step only, e.g. `git checkout -- <manifest> Cargo.lock` if the user uses git and approves, or restore from the saved checkpoint copies.
- Re-run the gates to confirm the tree is back at the previous checkpoint's state.
- Record why the step was rolled back and what would unblock it (upstream release, coordinated family upgrade, MSRV policy change).

## Reporting template

```text
Step N: <crate> <from> -> <to> (<patch|minor|major>)
Lockfile: <direct/transitive changes>
Migration: <files and nature of edits>
Gates:
  cargo check --workspace --all-targets        Passed | Failed | Not run
  cargo test --workspace                       ...
  cargo test --workspace --no-default-features ...
  cargo test --workspace --all-features        ...
  RUSTDOCFLAGS="-D warnings" cargo doc ...     ...
  cargo tree -d                                <baseline vs now>
  optional tools                               Not run (not installed) | ...
MSRV impact: <none | raised to x.y>
Public API / semver impact: <none | details>
Decision: checkpoint | rolled back (<reason>)
```
