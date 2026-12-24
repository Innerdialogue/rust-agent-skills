---
name: rust-github-actions-ci
description: "Design fast, secure, read-only GitHub Actions CI for Rust projects: least-privilege permissions (contents: read), SHA-pinned actions, dtolnay/rust-toolchain with Swatinem/rust-cache, separate fmt/clippy/test/doc jobs, MSRV and feature-matrix jobs (cargo-hack), concurrency cancellation for pull requests, and safe handling of secrets and untrusted PR code. Use when creating, reviewing, or speeding up Rust CI workflows."
---

# Rust GitHub Actions CI

## Overview

A Rust CI workflow should answer "is this change safe to merge?" quickly, reproducibly, and without granting more privilege than needed. Split independent checks into parallel jobs, cache compiled dependencies, pin every action, default to read-only tokens, and cancel superseded runs on pull requests.

## When to Use (and When Not To)

Use when:

- Creating `.github/workflows/*.yml` for a Rust crate or workspace.
- Reviewing CI for security issues (broad permissions, `pull_request_target` misuse, unpinned actions, secret exposure).
- CI is slow, flaky, or misses MSRV or feature-combination failures.
- Adding docs, clippy, or feature-matrix gates.

Do not use when:

- Building release artefacts for distribution across targets (see `rust-cross-compilation-and-release-builds`).
- Publishing to crates.io or cutting releases (see `rust-crate-publishing-checklist`, `rust-changelog-and-release-automation`).
- Configuring clippy lint levels themselves (see `rust-clippy-and-lint-configuration`).

## Core Rules

1. **Least privilege by default.** Set top-level `permissions: contents: read`. Grant more only to specific jobs that need it.
2. **Pin third-party actions to a full commit SHA**, with the version in a trailing comment. At minimum pin non-GitHub-owned actions; follow the repository's documented policy consistently.
3. **Use `dtolnay/rust-toolchain` for toolchains** (stable, MSRV, nightly) and install components via `components:`.
4. **Cache with `Swatinem/rust-cache`** after the toolchain step. Use `shared-key` or per-job keys deliberately to avoid cache thrash.
5. **One concern per job:** `fmt`, `clippy`, `test`, `doc`, `msrv`, `features`. Parallel jobs give faster feedback and clearer failures.
6. **Deny warnings in lint and doc jobs:** `cargo clippy --all-targets --all-features -- -D warnings` and `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps`.
7. **Test with `--locked`** so CI uses the committed `Cargo.lock`. Commit the lockfile for binaries and workspaces; for libraries, decide and document.
8. **Cancel superseded PR runs** with a `concurrency` group keyed on workflow and ref.
9. **Never run untrusted PR code with write permissions or secrets.** Do not use `pull_request_target` to check out and build PR head code.
10. **Set `timeout-minutes`** on every job to bound runaway builds.

## Workflow

### Step 1: Minimal secure baseline

Before (broad, unpinned, serial, no cache):

```yaml
name: CI
on: [push, pull_request]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: cargo build
      - run: cargo test
```

After:

```yaml
name: CI

on:
  push:
    branches: [main]
  pull_request:

permissions:
  contents: read

concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}

env:
  CARGO_TERM_COLOR: always

jobs:
  fmt:
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - uses: actions/checkout@v4 # pin to full SHA per policy
      - uses: dtolnay/rust-toolchain@stable
        with:
          components: rustfmt
      - run: cargo fmt --all -- --check

  clippy:
    runs-on: ubuntu-latest
    timeout-minutes: 20
    steps:
      - uses: actions/checkout@v4
      - uses: dtolnay/rust-toolchain@stable
        with:
          components: clippy
      - uses: Swatinem/rust-cache@v2
      - run: cargo clippy --locked --all-targets --all-features -- -D warnings

  test:
    runs-on: ubuntu-latest
    timeout-minutes: 30
    steps:
      - uses: actions/checkout@v4
      - uses: dtolnay/rust-toolchain@stable
      - uses: Swatinem/rust-cache@v2
      - run: cargo test --locked --all-features
      - run: cargo test --locked --doc --all-features

  doc:
    runs-on: ubuntu-latest
    timeout-minutes: 20
    steps:
      - uses: actions/checkout@v4
      - uses: dtolnay/rust-toolchain@stable
      - uses: Swatinem/rust-cache@v2
      - run: RUSTDOCFLAGS="-D warnings" cargo doc --locked --no-deps --all-features
```

Pinning example (replace the SHA with the real commit for the version you choose):

```yaml
- uses: Swatinem/rust-cache@<full-40-char-commit-sha> # v2.x.y
```

Tags are mutable; SHAs are not. Keep a comment with the human-readable version so updates are reviewable.

### Step 2: MSRV job

Read the MSRV from `Cargo.toml` (`package.rust-version`) or pin it explicitly. Check compilation on the minimum supported compiler; clippy and fmt run on stable only.

```yaml
  msrv:
    runs-on: ubuntu-latest
    timeout-minutes: 30
    steps:
      - uses: actions/checkout@v4
      - uses: dtolnay/rust-toolchain@master
        with:
          toolchain: "1.75"
      - uses: Swatinem/rust-cache@v2
      - run: cargo check --locked --all-targets --all-features
```

Notes:

- `dtolnay/rust-toolchain` uses the toolchain name as the ref for stable/beta/nightly; for an explicit version use `@master` with `toolchain:`, or another documented form, and pin the SHA.
- If MSRV cannot parse a dependency's newer manifest or lockfile format, pin those dependencies for the MSRV job or raise MSRV deliberately (see `rust-msrv-management`).

### Step 3: Feature-matrix job

```yaml
  features:
    runs-on: ubuntu-latest
    timeout-minutes: 30
    steps:
      - uses: actions/checkout@v4
      - uses: dtolnay/rust-toolchain@stable
      - uses: Swatinem/rust-cache@v2
      - uses: taiki-e/install-action@cargo-hack
      - run: cargo hack check --locked --feature-powerset --no-dev-deps --all-targets
```

For crates with many features, powerset explodes (2^n). Limit with `--depth 2` or test a curated list:

```yaml
      - run: cargo check --locked --no-default-features
      - run: cargo check --locked --no-default-features --features serde
      - run: cargo check --locked --all-features
```

Features must be additive; a matrix failure often reveals mutually exclusive features (see `rust-feature-flags-and-additive-features`).

### Step 4: Optional OS matrix

```yaml
  test-os:
    strategy:
      fail-fast: false
      matrix:
        os: [ubuntu-latest, macos-latest, windows-latest]
    runs-on: ${{ matrix.os }}
    timeout-minutes: 30
    steps:
      - uses: actions/checkout@v4
      - uses: dtolnay/rust-toolchain@stable
      - uses: Swatinem/rust-cache@v2
      - run: cargo test --locked --all-features
```

Use `fail-fast: false` so one OS failure does not hide others.

### Step 5: Required-checks gate (optional)

Branch protection needs stable check names. Add an aggregator job:

```yaml
  ci-ok:
    if: always()
    needs: [fmt, clippy, test, doc, msrv, features]
    runs-on: ubuntu-latest
    timeout-minutes: 5
    steps:
      - name: Verify all jobs succeeded
        run: |
          results="${{ join(needs.*.result, ' ') }}"
          echo "$results"
          for r in $results; do
            [ "$r" = "success" ] || exit 1
          done
```

### Step 6: Security review

- Confirm top-level `permissions: contents: read`.
- Confirm no job checks out untrusted code under `pull_request_target`.
- Confirm secrets are only referenced in jobs that need them, never echoed, and not available to fork PRs that run code.
- Confirm all third-party actions are pinned per policy.
- Confirm caches are not shared across trust boundaries in ways that let untrusted code poison a privileged workflow's cache.

See [Permissions, pinning, and untrusted code](references/permissions-pinning-and-untrusted-code.md) and [Job matrix and performance](references/job-matrix-and-performance.md).

## Common Anti-Patterns

| Anti-pattern | Risk | Fix |
| --- | --- | --- |
| No `permissions:` block | Default token may be broader than needed | `permissions: contents: read` at top level |
| `uses: some/action@main` | Mutable ref can change under you | Pin to full SHA |
| One giant serial job | Slow feedback, unclear failures | Split fmt/clippy/test/doc |
| No cache | Recompiles dependencies every run | `Swatinem/rust-cache` |
| `pull_request_target` + checkout of PR head | Untrusted code runs with secrets/write token | Use `pull_request`; keep privileged steps separate |
| `cargo update` in CI or omitting `--locked` | CI tests dependency versions users do not get | Commit lockfile, use `--locked` |
| Clippy without `--all-targets` | Tests, benches, examples unlinted | Add `--all-targets` |
| Feature powerset on 15 features | Thousands of builds, timeouts | `--depth` or curated features |
| No `concurrency` | Stale PR runs waste minutes | Cancel in-progress PR runs |
| Echoing `${{ secrets.X }}` or env dumps | Secret leakage in logs | Never print secrets; mask deliberately |

## Stop Rules

- Stop and ask before adding any job that needs write permissions, publishes, or uses secrets; describe exactly which permission and why.
- Stop and flag, do not "fix silently", any `pull_request_target` workflow that checks out PR code.
- Stop and report if the repository has no lockfile and the task requires `--locked`; propose committing one.
- Do not modify release, publish, or deployment workflows unless asked.
- Do not claim CI passes unless the workflow actually ran; local equivalents (`cargo fmt --check`, `cargo clippy`, `cargo test`) are proxies.

## References

- [references/permissions-pinning-and-untrusted-code.md](references/permissions-pinning-and-untrusted-code.md) — least-privilege permissions, SHA pinning policy, fork PR and `pull_request_target` safety, secrets hygiene.
- [references/job-matrix-and-performance.md](references/job-matrix-and-performance.md) — job layout, caching keys, feature matrices, MSRV, and a review checklist.
