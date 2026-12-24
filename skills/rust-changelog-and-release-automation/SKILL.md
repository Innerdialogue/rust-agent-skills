---
name: rust-changelog-and-release-automation
description: "Set up and run maintainable releases for Rust crates and workspaces — Keep a Changelog entries driven by Conventional Commits with git-cliff (cliff.toml), automated version bumps and release PRs with release-plz or cargo-release including workspace dependency ordering, pre-release dry-run gates (cargo publish --dry-run --locked, cargo-semver-checks, cargo test --all-features), annotated or signed tags (vX.Y.Z), GitHub Release artifacts with SHA-256 checksums or attestations, and scoped publish credentials (crates.io trusted publishing via OIDC). Use when preparing a release, automating changelogs, or fixing a broken release pipeline."
---

# Rust Changelog and Release Automation

## Overview

A release is a repeatable pipeline, not a manual checklist remembered from last time. The reliable shape is: **conventional commits -> generated changelog -> version bump in a release PR -> gates -> merge -> tag -> publish -> GitHub Release with artifacts and checksums**. Humans approve the release PR and the publish; automation does the bookkeeping.

Publishing to crates.io, pushing tags, and creating GitHub Releases are externally visible and partly irreversible (a crates.io version can be yanked but never replaced). Prepare everything, run dry runs, and stop before those steps unless explicitly approved.

## When to Use (and When Not To)

Use this skill when:

- Setting up or fixing changelog generation (`CHANGELOG.md`, git-cliff, `cliff.toml`).
- Adopting release-plz or cargo-release for version bumps, tags, and publishing.
- Releasing a workspace with several interdependent crates.
- Preparing release artifacts (binaries, archives, SHA-256 checksums, attestations) for a GitHub Release.
- Moving crates.io publishing to trusted publishing (OIDC) or tightening token scope.
- A release went out with a wrong version, missing changelog entry, or missing artifacts.

Do **not** use this skill for:

- Deciding whether a change is breaking (see `rust-semver-and-breaking-changes`), though its result feeds the bump level.
- crates.io metadata, packaging and yank decisions in detail (see `rust-crate-publishing-checklist`).
- Building cross-compiled binaries (see a cross-compilation/release-build skill).

## Core Rules

1. **One source of truth for "what changed".** Use Conventional Commits (`feat:`, `fix:`, `feat!:`/`BREAKING CHANGE:`) so changelog and bump level can be derived.
2. **Keep a Changelog structure.** Group entries under `Added`, `Changed`, `Deprecated`, `Removed`, `Fixed`, `Security`; keep an `[Unreleased]` section; newest version first; dates as `YYYY-MM-DD`.
3. **Write for users, not for git.** Changelog lines describe user-visible effects; skip pure noise (`chore: fmt`, `ci:`) or group it separately.
4. **Derive the bump from SemVer impact.** Breaking public API -> major (minor for `0.x`); new functionality -> minor (patch for `0.x`); fixes -> patch. Pre-1.0 crates treat minor bumps as potentially breaking.
5. **Prefer a release PR.** release-plz (or an equivalent PR flow) proposes version bumps and changelog updates for review before anything is tagged or published.
6. **Release workspace crates in dependency order.** Dependencies first (leaf crates), then dependents; internal path dependencies must carry versions.
7. **Gate before release.** `cargo fmt --check`, clippy with warnings denied, `cargo test --all-features`, `cargo publish --dry-run --locked`, and cargo-semver-checks against the last release.
8. **Tag the released commit.** Annotated tags (`git tag -a`), signed where the project signs releases; `vX.Y.Z` for single-crate repos, `<crate>-vX.Y.Z` for independently versioned workspace crates.
9. **Ship verifiable artifacts.** Attach archives, a `SHA256SUMS` file, and optionally build provenance attestations.
10. **Scope credentials.** Prefer crates.io trusted publishing (OIDC, short-lived tokens) over long-lived API tokens; if tokens are used, scope them to specific crates and actions and store them as CI secrets. Never commit tokens.
11. **Never publish, tag-push, or create releases without explicit approval.**

## Workflow

### Step 1: Commit convention

```text
feat(parser): support trailing commas in config arrays
fix(cli): return exit code 2 on invalid --format values
perf(core): reuse scratch buffer in decoder
docs: clarify MSRV policy
feat!: remove deprecated Config::load_from_str

BREAKING CHANGE: Config::load_from_str was removed; use Config::parse.
```

- Enforce with CI (a commit-lint check) or document the convention in `CONTRIBUTING.md`.
- Squash-merge repositories should make the PR title the conventional commit.

### Step 2: Changelog with git-cliff

Before (hand-maintained, inconsistent):

```markdown
## 1.3
- stuff
- fixed bug
```

After: generate from commits and review the output.

```sh
git cliff --unreleased --tag v1.4.0 --prepend CHANGELOG.md   # add next section
git cliff --latest                                          # print latest section only
```

Minimal original `cliff.toml`:

```toml
[changelog]
header = "# Changelog\n\nAll notable changes to this project are documented here.\n"
body = """
{% if version %}## [{{ version | trim_start_matches(pat="v") }}] - {{ timestamp | date(format="%Y-%m-%d") }}{% else %}## [Unreleased]{% endif %}
{% for group, commits in commits | group_by(attribute="group") %}
### {{ group }}
{% for commit in commits %}
- {% if commit.scope %}**{{ commit.scope }}:** {% endif %}{{ commit.message | upper_first }}
{%- endfor %}
{% endfor %}
"""
trim = true

[git]
conventional_commits = true
filter_unconventional = false
split_commits = false
commit_parsers = [
  { message = "^feat", group = "Added" },
  { message = "^fix", group = "Fixed" },
  { message = "^perf", group = "Changed" },
  { message = "^refactor", group = "Changed" },
  { message = "^revert", group = "Removed" },
  { message = "^doc", group = "Documentation" },
  { message = "^chore\\(release\\)", skip = true },
  { message = "^chore|^ci|^test|^style", group = "Maintenance" },
]
protect_breaking_commits = true
filter_commits = false
tag_pattern = "v[0-9].*"
sort_commits = "oldest"
```

- `protect_breaking_commits = true` keeps breaking commits even if a later parser would skip them; surface them under a "Breaking" heading if you add a `{ field = "breaking", value = true }` parser first.
- Edit generated text before release: merge duplicates, rewrite internal jargon, add migration notes for breaking changes.
- Details: [Changelog and tooling configuration](references/changelog-and-tooling-config.md).

### Step 3: Choose the release tool

| Need | release-plz | cargo-release |
|------|-------------|---------------|
| PR-based review before release | Built in (`release-plz release-pr`) | Not PR-based; runs locally or in CI |
| Workspace with many crates, per-crate changelogs | Strong fit | Supported; more manual coordination |
| Simple single crate, maintainer runs commands | Works | Simple: `cargo release patch` |
| Changelog generation | Built in (git-cliff based) | Usually paired with git-cliff or manual edits |
| Publish via CI on merge | Built in (`release-plz release`) | `cargo release --execute` in CI |

Either is fine; use one, not both, on the same repository.

release-plz outline (`release-plz.toml`):

```toml
[workspace]
semver_check = true
publish_timeout = "20m"

[[package]]
name = "acme-core"
changelog_path = "CHANGELOG.md"
```

cargo-release outline:

```sh
cargo release patch            # dry run by default: shows planned changes
cargo release patch --execute  # performs bump, commit, tag, publish (needs approval)
```

### Step 4: Workspace ordering

1. Compute internal dependencies (`cargo metadata --no-deps`).
2. Release leaves first: crates whose internal dependencies are already released.
3. Every internal dependency has a version next to its path:

```toml
[dependencies]
acme-core = { path = "../acme-core", version = "1.4.0" }
```

4. Decide versioning policy: **independent** versions (each crate bumps on its own changes; tags `acme-core-v1.4.0`) or **lockstep** (one version for all; tag `v1.4.0`). Independent is the default for libraries with separate consumers.
5. Wait for the registry index to update before publishing or dry-running dependents.

### Step 5: Pre-release gates

```sh
cargo fmt --all --check
cargo clippy --workspace --all-targets --all-features -- -D warnings
cargo test --workspace --all-features
cargo test --workspace --no-default-features
cargo test --doc --workspace
cargo semver-checks check-release -p acme-core      # compares against latest published version
cargo package --list -p acme-core
cargo publish --dry-run --locked -p acme-core
```

- If cargo-semver-checks reports a breaking change but the planned bump is minor/patch, fix the bump or the API before release.
- Record each gate as Passed / Failed / Not run. A missing tool means `Not run`, not Passed.

### Step 6: Version, changelog, tag

- `Cargo.toml` version equals the changelog heading and the tag (minus prefix).
- Update internal dependency version requirements to the versions being released.
- Tag after the release commit is on the default branch:

```sh
git tag -a v1.4.0 -m "acme-core 1.4.0"
git tag -s v1.4.0 -m "acme-core 1.4.0"   # signed, if the project signs tags
```

Pushing tags is externally visible: stop for approval.

### Step 7: Artifacts, checksums, attestations

```sh
tar -czf acme-cli-v1.4.0-x86_64-unknown-linux-musl.tar.gz -C dist acme-cli
sha256sum acme-cli-v1.4.0-*.tar.gz > SHA256SUMS
sha256sum -c SHA256SUMS
```

- `cargo-dist` can generate release workflows, archives, installers and checksums for binary projects.
- GitHub artifact attestations (build provenance) let users verify `gh attestation verify <artifact> -R <owner>/<repo>`; they need `id-token: write` and `attestations: write` permissions in the release job.
- Checksums detect corruption and tampering only if distributed over a trusted channel alongside the release.

### Step 8: Publish credentials

- **Trusted publishing (OIDC):** configure the crate on crates.io with the GitHub repository, workflow file and environment; the workflow requests `id-token: write`, exchanges the OIDC token for a short-lived crates.io token, publishes, and the token expires. No long-lived secret stored.
- **API tokens:** if used, restrict to the specific crates and to publish/yank as needed, store as a CI secret, rotate regularly.
- Give release jobs the minimum `permissions`; keep `contents: write` only where tags or releases are created.

```yaml
permissions:
  contents: read

jobs:
  publish:
    permissions:
      id-token: write   # required for OIDC trusted publishing
      contents: read
    environment: release
```

Details: [Release gates, artifacts and credentials](references/release-gates-and-artifacts.md).

### Step 9: Stop before irreversible steps

Present: planned versions per crate, changelog diff, gate results, tags to create, artifacts, and the exact publish commands. Then stop and wait for explicit approval.

## Common Anti-Patterns

| Anti-pattern | Why it hurts | Do instead |
|--------------|--------------|------------|
| Changelog written from memory at release time | Missing or wrong entries | Generate from conventional commits, then edit |
| Raw commit dump as changelog | Noise, no user-facing meaning | Group by type, rewrite for users |
| Bumping versions by hand in many crates | Missed internal dependency versions | release-plz / cargo-release with workspace awareness |
| Publishing dependents before dependencies | Dependents cannot resolve new versions | Leaf-first order |
| Skipping `--dry-run --locked` | Failures after irreversible publish | Always dry-run with `--locked` |
| Ignoring cargo-semver-checks output | Accidental breaking release in minor/patch | Treat findings as release blockers until classified |
| Lightweight tags for releases | No tagger/date metadata; signing impossible | Annotated (`-a`) or signed (`-s`) tags |
| Long-lived crates.io token with full scope in CI | Large blast radius if leaked | Trusted publishing or scoped tokens |
| Token in `Cargo.toml`, scripts, or logs | Credential leak | CI secrets / OIDC; never echo tokens |
| Releasing from a dirty or unreviewed branch | Tag does not match reviewed code | Release PR merged to default branch |
| Artifacts without checksums | Users cannot verify downloads | Attach `SHA256SUMS` and/or attestations |

## Stop Rules

Stop and ask the user when:

- The next action publishes to crates.io, pushes tags, creates or edits a GitHub Release, or yanks a version, and explicit approval for that version has not been given.
- Credentials, trusted-publishing configuration, or registry access are missing.
- The SemVer bump level is unclear, or cargo-semver-checks disagrees with the planned bump.
- Workspace versioning policy (independent vs lockstep) is undecided.
- A gate fails or could not run: report it; do not mark the release ready.
- Generated changelog content includes anything sensitive (internal URLs, secrets, private issue details).

## References

- [Changelog and tooling configuration](references/changelog-and-tooling-config.md)
- [Release gates, artifacts and credentials](references/release-gates-and-artifacts.md)
