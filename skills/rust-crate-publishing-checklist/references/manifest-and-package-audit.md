# Manifest and Package Audit

## 1. Metadata checklist

| Field | Required by crates.io | Check |
|-------|-----------------------|-------|
| `name` | Yes | Available, matches intended crate; rename after publish is impossible |
| `version` | Yes | New, unused, correct SemVer level |
| `description` | Yes | One line, says what the crate does |
| `license` / `license-file` | Yes | SPDX expression (`MIT`, `MIT OR Apache-2.0`); license files shipped |
| `repository` | Recommended | Real, public URL |
| `documentation` | Recommended | Usually `https://docs.rs/<crate>` |
| `homepage` | Optional | Project site if different from repo |
| `readme` | Recommended | Path exists and is packaged |
| `keywords` | Recommended | <= 5, <= 20 chars each, valid characters |
| `categories` | Recommended | Valid crates.io slugs, <= 5 |
| `rust-version` | Recommended | Matches CI MSRV job |
| `edition` | Recommended | Explicit |
| `publish` | Optional | `false` for internal crates; registry allowlist if used |
| `include` / `exclude` | Optional | One strategy, audited by listing |

Workspace inheritance for shared fields:

```toml
# root Cargo.toml
[workspace.package]
edition = "2021"
rust-version = "1.75"
license = "MIT OR Apache-2.0"
repository = "https://github.com/innerdialogue/acme"

# crates/acme-cli/Cargo.toml
[package]
name = "acme-cli"
version = "0.3.0"
edition.workspace = true
rust-version.workspace = true
license.workspace = true
repository.workspace = true
description = "Command-line interface for Acme configuration files"
```

Inspect the normalized manifest that will be published:

```sh
cargo package --list -p acme-cli
cargo package -p acme-cli --locked
tar -xOf target/package/acme-cli-0.3.0.crate acme-cli-0.3.0/Cargo.toml
```

## 2. Package contents rules

- Default: VCS-tracked files, with Cargo adding manifest, lockfile, and VCS metadata files as applicable, minus `.exclude` and Cargo's own ignores.
- `include` switches to an allowlist; when `include` is set, `exclude` has no effect.
- Patterns use gitignore-style globs.
- Files outside the package directory cannot be included; workspace-level README/LICENSE must be copied or symlinked into the crate (symlinks are followed and stored as files).
- `[dev-dependencies]` are kept in the published manifest; path-only dev-dependencies without versions are stripped.

Audit procedure:

1. `cargo package --list -p <crate> > /tmp/pkg-list.txt`.
2. Confirm present: `Cargo.toml`, `src/**`, README, license files, `build.rs` and its inputs, files used by `include_str!`/`include_bytes!`, test fixtures used by packaged tests.
3. Confirm absent: `target/`, `.env*`, key/cert files, editor/OS files, CI configs if unwanted, large media, benchmarks' big datasets.
4. Check size: `ls -l target/package/<crate>-<version>.crate` after `cargo package`.
5. Build the packaged crate exactly as publish does: `cargo publish --dry-run --locked -p <crate>`.

## 3. Typical dry-run failures

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| `missing field \`description\`` / license error from registry | Metadata absent | Add fields |
| Verification fails: file not found for `include_str!` | File excluded from package | Adjust `include`/`exclude` |
| `unable to verify` lockfile needs update with `--locked` | Stale `Cargo.lock` | Regenerate and commit |
| `dependency ... does not specify a version` | Path-only dependency | Add `version` |
| `no matching package named ...` for internal crate | Dependency not yet published | Publish leaf first |
| README missing on crates.io | `readme` path wrong or excluded | Fix path, re-list |
| Package too large | Assets included | `exclude` or move assets |

## 4. Pre-publish gate list

```sh
cargo fmt --check
cargo clippy --all-targets --all-features -- -D warnings
cargo test
cargo test --all-features
cargo test --no-default-features
cargo test --doc
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps --all-features
cargo package --list
cargo publish --dry-run --locked
```

Record each as `Passed` / `Failed` / `Not run`.
