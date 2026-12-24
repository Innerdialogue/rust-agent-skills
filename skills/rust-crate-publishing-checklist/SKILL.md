---
name: rust-crate-publishing-checklist
description: Prepare and verify a Rust crate before publishing to crates.io — audit Cargo.toml metadata (description, license, repository, documentation, readme, keywords, categories, rust-version), control and audit tarball contents with include/exclude and cargo package --list, verify with cargo publish --dry-run --locked and cargo test --doc, configure docs.rs ([package.metadata.docs.rs], docsrs cfg), order workspace publishes leaf-first, and choose yank vs patch release. Use for release prep, publish failures, or bloated/missing packaged files.
---

# Rust Crate Publishing Checklist

## Overview

A crates.io release is permanent: a published version can be yanked but never deleted or replaced. Everything that ships in the `.crate` tarball, the manifest metadata, and the docs.rs build should be checked **before** `cargo publish`. This skill is a gate sequence: metadata, contents, build verification, docs, ordering, then the release decision.

Publishing itself is an externally visible, irreversible action. Run every check and stop before the real upload unless the user has explicitly approved publishing that exact version.

## When to Use (and When Not To)

Use this skill when:

- Preparing a release of a library or binary crate to crates.io.
- `cargo publish` fails on missing metadata, oversized package, or verification errors.
- The packaged crate is missing files (README, license, test fixtures) or contains junk (build output, large assets, secrets).
- docs.rs builds fail or feature-gated items lack documentation labels.
- Publishing several crates from one workspace.
- Deciding whether to yank a version or publish a fixed patch.

Do **not** use this skill for:

- Deciding whether a change is breaking (see `rust-semver-and-breaking-changes`).
- Setting or bumping the MSRV itself (see `rust-msrv-management`).
- Designing the public API or re-export facade (see `rust-public-api-design`, `rust-module-visibility-and-reexports`).

## Core Rules

1. **Publish from a clean, committed tree.** No uncommitted edits, no untracked generated files you did not intend to ship.
2. **Dry-run before publish.** `cargo publish --dry-run --locked` must pass, including the verification build of the packaged crate.
3. **Audit the file list.** Inspect `cargo package --list`; never assume `.gitignore` or defaults did what you expect.
4. **Metadata is part of the product.** `description`, `license`, `repository`, `readme`, `keywords`, `categories`, and `rust-version` are how users find and trust the crate.
5. **Docs are verified, not assumed.** Run `cargo test --doc` and build docs with warnings denied.
6. **Leaf crates first.** In a workspace, publish dependencies before the crates that depend on them, and give every path dependency a version.
7. **Yank is not delete, and not a fix.** Yanking stops new dependents from selecting a version; existing lockfiles keep using it. Ship a patch for bugs.
8. **Never publish without explicit approval** of the crate name and version.

## Workflow

### Step 1: Metadata

Before (minimal manifest that crates.io rejects or that renders poorly):

```toml
[package]
name = "acme-core"
version = "0.3.0"
edition = "2021"
```

After:

```toml
[package]
name = "acme-core"
version = "0.3.0"
edition = "2021"
rust-version = "1.75"
description = "Core types and validation for Acme configuration files"
license = "MIT OR Apache-2.0"
repository = "https://github.com/innerdialogue/acme"
documentation = "https://docs.rs/acme-core"
readme = "README.md"
keywords = ["config", "validation"]
categories = ["config", "parsing"]

[package.metadata.docs.rs]
all-features = true
rustdoc-args = ["--cfg", "docsrs"]
```

Rules:

- crates.io requires `description` and `license` (or `license-file`). Use an SPDX expression for `license`.
- `keywords`: at most 5, each at most 20 characters, ASCII alphanumerics plus `-`, `_`, starting with a letter. `categories`: valid crates.io category slugs, at most 5.
- `readme` defaults to `README.md` if present; set it explicitly when the path differs. Relative links in the README should be absolute URLs, because crates.io renders the README outside the repo tree.
- Workspace members should inherit shared fields: `license.workspace = true`, `repository.workspace = true`, `rust-version.workspace = true`.
- Mark crates that must never be published: `publish = false`.
- Details: [Manifest and package audit](references/manifest-and-package-audit.md).

### Step 2: Version and changelog

- The version in `Cargo.toml` is new and not already on crates.io.
- The version matches the SemVer impact of the changes since the last release.
- `CHANGELOG.md` has an entry for this version.
- Path/workspace dependencies use the versions that will exist on crates.io.

### Step 3: Package contents

By default Cargo packages files tracked by the VCS (plus `Cargo.toml`, normalized manifest, `Cargo.lock` where appropriate), minus `exclude`, or exactly the `include` set if `include` is given. If both are present, `include` wins.

```sh
cargo package --list            # files that will be in the .crate
cargo package --locked          # build target/package/<name>-<version>.crate and verify it
```

Allowlist style (predictable for libraries):

```toml
[package]
include = [
    "src/**",
    "README.md",
    "LICENSE-*",
    "CHANGELOG.md",
    "tests/**",
    "examples/**",
]
```

Denylist style (keep VCS tracking, drop noise):

```toml
[package]
exclude = ["assets/large-demo.mp4", "benches/data/**", ".github/**"]
```

Check:

- README, license files, and any files referenced by `include_str!`/`include_bytes!` or tests are present.
- No `target/`, editor files, credentials, `.env`, large binaries, or private fixtures.
- Size is within crates.io limits (the upload limit is 10 MiB compressed); large test data belongs elsewhere or behind `exclude`.
- Build scripts (`build.rs`) and their inputs are included.

### Step 4: Dry-run verification

```sh
cargo publish --dry-run --locked
```

- `--locked` fails if `Cargo.lock` would change, catching stale lockfiles.
- The dry run packages the crate, unpacks it, and builds it. Failures here often mean a file is missing from the package (not from your working tree).
- Also run the normal gates on the source tree:

```sh
cargo fmt --check
cargo clippy --all-targets --all-features -- -D warnings
cargo test --all-features
cargo test --no-default-features
```

### Step 5: Docs and docs.rs

```sh
cargo test --doc
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps --all-features
```

- Doctests in README included via `#![doc = include_str!("../README.md")]` are compiled by `cargo test --doc`; keep README examples valid.
- docs.rs builds with the settings in `[package.metadata.docs.rs]`. `all-features = true` documents optional features; `rustdoc-args = ["--cfg", "docsrs"]` enables the docs-only cfg.

```rust
#![cfg_attr(docsrs, feature(doc_cfg))]

/// Parse a configuration string.
#[cfg(feature = "parse")]
#[cfg_attr(docsrs, doc(cfg(feature = "parse")))]
pub fn parse(input: &str) -> Result<Config, ParseError> {
    todo!()
}
```

- On older nightlies the feature was named `doc_auto_cfg` (deprecated and merged into `doc_cfg`); docs.rs tracks current nightly, so prefer `doc_cfg` and `doc(cfg(...))`. The `docsrs` cfg guard keeps stable builds working, since these are nightly rustdoc features.
- Details: [docs.rs, examples, and yank policy](references/docsrs-examples-and-yank.md).

### Step 6: Workspace publish order

1. Build the dependency graph of publishable members (`cargo metadata --no-deps`).
2. Publish crates with no unpublished internal dependencies first (leaves), then dependents.
3. Every internal dependency needs a `version` alongside `path`:

```toml
[workspace.dependencies]
acme-core = { path = "crates/acme-core", version = "0.3.0" }
```

4. Dry-run dependents only after their dependencies exist on crates.io, or use workspace publishing if the installed Cargo supports it (`cargo publish --workspace --dry-run`); otherwise publish one crate at a time with `-p <name>` and wait for the index to update between steps.
5. Crates with `publish = false` are skipped and must not be dependencies of published crates.

### Step 7: Stop before upload

Present the checklist result and the exact command (`cargo publish -p <name>`), then stop. Run the real publish only after explicit approval.

### Step 8: After release: yank vs patch

| Situation | Action |
|-----------|--------|
| Bug, wrong docs, broken feature | Publish a fixed patch version; optionally yank the bad one |
| Security issue or unsoundness | Publish a fix, then yank the affected versions; announce |
| Accidental publish of secrets | Rotate the secret immediately; yanking does not remove the file |
| Version published with wrong SemVer level | Publish a corrective release; do not try to reuse the version number |
| Broken only for a rare target | Patch; yank only if it harms users who resolve fresh |

```sh
cargo yank --version 0.3.1 acme-core
cargo yank --version 0.3.1 acme-core --undo
```

Yanking prevents new lockfiles from selecting that version unless pinned exactly; existing `Cargo.lock` files continue to use it. The version number can never be reused.

## Common Anti-Patterns

| Anti-pattern | Why it hurts | Do instead |
|--------------|--------------|------------|
| Publishing without `--dry-run` | Errors found after an irreversible upload | Always dry-run with `--locked` |
| Not listing package contents | Missing README/license/fixtures or leaked files | `cargo package --list` every release |
| Both `include` and `exclude` set, expecting a merge | `exclude` is ignored when `include` is set | Use one strategy |
| Path dependencies without versions | Publish fails or dependents cannot resolve | `path` + `version` |
| Publishing workspace dependents before leaves | Dependency version not yet on the index | Leaf-first order |
| README with relative links/images | Broken rendering on crates.io | Absolute URLs |
| `#![feature(doc_cfg)]` without `cfg_attr(docsrs, ...)` | Stable builds fail | Guard with the `docsrs` cfg |
| Yanking to "remove" a bad release | Files stay downloadable; lockfiles still use it | Patch release; rotate leaked secrets |
| Dirty tree or uncommitted version bump | Packaged content differs from the tag | Commit first, tag the released commit |

## Stop Rules

Stop and ask the user when:

- The next step is the actual `cargo publish`, `cargo yank`, or owner/permission change, and explicit approval for that crate and version has not been given.
- Credentials are missing or publishing would require logging in.
- The package list contains anything that looks sensitive (keys, tokens, `.env`, private data).
- The SemVer level of the version bump is unclear or contested.
- A workspace dependency is unpublished and owned by someone else.
- docs.rs or dry-run verification fails for reasons outside the crate (registry outage, network unavailable): report `Not run` or `Failed`, never "ready to publish".

## References

- [Manifest and package audit](references/manifest-and-package-audit.md)
- [docs.rs, examples, and yank policy](references/docsrs-examples-and-yank.md)
