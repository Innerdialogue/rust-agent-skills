# Changelog and Tooling Configuration

## 1. Keep a Changelog layout

```markdown
# Changelog

All notable changes to this project are documented in this file.

## [Unreleased]

## [1.4.0] - 2026-03-02

### Added
- Parser accepts trailing commas in arrays.

### Fixed
- CLI returns exit code 2 for invalid `--format` values.

### Security
- Reject config files larger than 4 MiB before parsing.

## [1.3.1] - 2026-01-18

### Fixed
- Correct off-by-one in span calculation.

[Unreleased]: https://github.com/innerdialogue/acme/compare/v1.4.0...HEAD
[1.4.0]: https://github.com/innerdialogue/acme/compare/v1.3.1...v1.4.0
[1.3.1]: https://github.com/innerdialogue/acme/releases/tag/v1.3.1
```

| Section | Use for |
|---------|---------|
| Added | New features |
| Changed | Changes in existing behaviour |
| Deprecated | Features to be removed later |
| Removed | Features removed in this release |
| Fixed | Bug fixes |
| Security | Vulnerability fixes |
| Breaking (optional extra) | Migration notes for incompatible changes |

## 2. Conventional Commit -> bump level

| Commit | Stable (>= 1.0) | Pre-1.0 (0.x) |
|--------|-----------------|---------------|
| `fix:`, `perf:` | patch | patch |
| `feat:` | minor | patch |
| `feat!:`, `fix!:`, or `BREAKING CHANGE:` footer | major | minor |
| `docs:`, `chore:`, `ci:`, `test:` | none by themselves | none by themselves |

Public API includes more than function signatures: public fields, enum variants, trait bounds, auto-trait impls, feature flags, re-exported dependency types, and MSRV. Confirm the bump with cargo-semver-checks and a manual API review.

## 3. git-cliff commands

```sh
git cliff --init                      # create cliff.toml (then customize)
git cliff -o CHANGELOG.md             # regenerate full changelog
git cliff --unreleased --tag v1.4.0   # preview next release section
git cliff --bumped-version            # suggested next version from commits
```

Review generated output before committing it; generators cannot judge wording.

## 4. Per-crate changelogs in a workspace

- Keep `crates/<name>/CHANGELOG.md` per published crate, or one root changelog with crate-scoped entries. Pick one and stay consistent.
- With independent versions, filter commits by path so a crate's changelog lists only its changes. git-cliff supports path filtering (`--include-path`), and release-plz maintains per-package changelogs.
- Tag format must match the changelog compare links: `<crate>-vX.Y.Z` for independent versions.

## 5. release-plz flow

1. `release-plz release-pr` workflow runs on pushes to the default branch and opens/updates a release PR with bumped versions and changelog updates.
2. A maintainer reviews the PR: versions, changelog wording, SemVer level.
3. Merging the release PR triggers `release-plz release`, which tags and publishes released crates.

Requirements: the workflow token must be allowed to open PRs (or use a dedicated token/app so downstream workflows trigger), and publishing needs trusted publishing or a registry token.

## 6. cargo-release flow

```sh
cargo release changes                 # commits since last release
cargo release patch                   # dry run
cargo release patch --execute         # bump, commit, tag, push, publish
cargo release -p acme-core minor      # one workspace member
```

Without `--execute`, cargo-release performs a dry run. Run the dry run and review it before any `--execute`, which needs approval.

## 7. Changelog review checklist

- [ ] Version and date match `Cargo.toml` and the tag.
- [ ] Breaking changes are listed with migration guidance.
- [ ] Security fixes are described without exploit details before users can upgrade, if disclosure policy requires.
- [ ] No internal-only noise unless grouped under Maintenance.
- [ ] Links to compare views resolve.
- [ ] `[Unreleased]` is present and empty or accurate after release.
