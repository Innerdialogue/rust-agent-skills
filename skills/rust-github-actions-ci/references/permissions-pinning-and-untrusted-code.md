# Permissions, Pinning, and Untrusted Code

Security checklist for Rust CI workflows on GitHub Actions.

## Permissions

Default: read-only.

```yaml
permissions:
  contents: read
```

| Need | Permission | Where |
| --- | --- | --- |
| Checkout, build, test | `contents: read` | Default for CI |
| Upload test coverage to a PR comment via API | usually avoid; prefer artefacts | Separate job |
| Upload workflow artefacts | none extra (`actions/upload-artifact`) | Any |
| Create GitHub Release | `contents: write` | Release workflow only |
| OIDC to a cloud provider | `id-token: write` | Deploy workflow only |
| Comment on PRs | `pull-requests: write` | Dedicated, trusted job |

Rules:

- Set permissions at workflow level; widen per job only when required.
- CI (build/test/lint) never needs write permissions.
- If an organisation sets default token permissions to read-only, still declare `permissions:` explicitly for clarity.

## Pinning actions

| Reference style | Mutable? | Recommendation |
| --- | --- | --- |
| `@main` / branch | Yes | Never |
| `@v2` tag | Yes (tags can move) | Only if policy allows for trusted owners |
| Full 40-char commit SHA | No | Preferred for all third-party actions |

```yaml
- uses: actions/checkout@<full-sha> # v4.x.y
- uses: dtolnay/rust-toolchain@<full-sha> # stable
- uses: Swatinem/rust-cache@<full-sha> # v2.x.y
```

- Resolve the SHA from the action's release tag and record the version in a comment.
- Use Dependabot (`package-ecosystem: github-actions`) to propose SHA updates.
- Docker-based actions can be pinned by image digest.

## Triggers and untrusted code

| Trigger | Runs workflow from | Token / secrets for fork PRs | Safe to build PR code? |
| --- | --- | --- | --- |
| `pull_request` | Merge ref of PR | Read-only token, no secrets | Yes |
| `push` | Pushed branch | Full repo context | Yes (trusted writers) |
| `pull_request_target` | Base branch | Write token, secrets available | Only if PR code is NOT checked out or executed |
| `workflow_run` | Default branch | Privileged | Treat downloaded artefacts as untrusted |

Hazards:

- `pull_request_target` that checks out `github.event.pull_request.head.sha` and runs `cargo build` executes attacker-controlled `build.rs` and proc macros with privileged credentials.
- Script injection: interpolating `${{ github.event.pull_request.title }}` or branch names directly into `run:` lets crafted text execute shell commands. Pass such values through `env:` and quote them.

```yaml
# Avoid
- run: echo "${{ github.event.pull_request.title }}"

# Prefer
- env:
    PR_TITLE: ${{ github.event.pull_request.title }}
  run: echo "$PR_TITLE"
```

Remember: Cargo runs arbitrary code at build time (`build.rs`, proc macros). Any job that compiles untrusted Rust runs untrusted code.

## Secrets hygiene

- Only expose secrets to jobs that need them, on trusted triggers.
- Never `echo` secrets, dump `env`, or run `set -x` around secret use.
- Prefer OIDC (`id-token: write`) over long-lived cloud keys for deploys.
- Do not store registry tokens in `Cargo.toml`, `.cargo/config.toml`, or committed files.

## Cache poisoning

- Caches are scoped by branch; PR caches can be restored by later runs on the base branch depending on configuration.
- Do not restore caches produced by untrusted workflows into privileged release/publish workflows.
- Keep release builds in separate workflows with their own cache keys, or build without cache for releases.

## Review checklist

- [ ] Top-level `permissions: contents: read`.
- [ ] Write permissions only in release/deploy jobs, justified.
- [ ] All third-party actions pinned to SHAs with version comments.
- [ ] No `pull_request_target` executing PR code.
- [ ] No untrusted `github.event.*` strings interpolated into `run:`.
- [ ] Secrets absent from CI test jobs for fork PRs.
- [ ] `timeout-minutes` on every job.
