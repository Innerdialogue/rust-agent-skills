# Release Gates, Artifacts and Credentials

## 1. Gate matrix

| Gate | Command | Blocks release when |
|------|---------|---------------------|
| Format | `cargo fmt --all --check` | Any diff |
| Lints | `cargo clippy --workspace --all-targets --all-features -- -D warnings` | Any warning |
| Tests | `cargo test --workspace --all-features` | Any failure |
| Feature floor | `cargo test --workspace --no-default-features` | Failure without default features |
| Doctests | `cargo test --doc --workspace` | Broken examples |
| MSRV | `cargo +<msrv> check --workspace --locked` | MSRV build fails |
| SemVer | `cargo semver-checks check-release -p <crate>` | Breaking change with non-major bump |
| Package contents | `cargo package --list -p <crate>` | Missing or sensitive files |
| Publish dry run | `cargo publish --dry-run --locked -p <crate>` | Packaging or verification failure |
| Changelog | Inspect diff | Missing entry or wrong version |

Report each as Passed / Failed / Not run.

## 2. Workspace release order example

```text
acme-macros   (no internal deps)      -> release first
acme-core     (depends on macros)     -> second
acme-cli      (depends on core)       -> last
```

- Detect cycles: crates in a dependency cycle cannot be published independently; merge them or break the cycle.
- `publish = false` crates are skipped but may still need version bumps if published crates depend on them (they must not).

## 3. Tags

| Repository layout | Tag format | Example |
|-------------------|-----------|---------|
| Single crate | `vX.Y.Z` | `v1.4.0` |
| Workspace, lockstep | `vX.Y.Z` | `v1.4.0` |
| Workspace, independent | `<crate>-vX.Y.Z` | `acme-core-v1.4.0` |
| Pre-release | suffix | `v2.0.0-rc.1` |

```sh
git tag -a v1.4.0 -m "Release 1.4.0"
git verify-tag v1.4.0      # for signed tags
```

Never move or reuse a tag that corresponds to a published crates.io version; publish a new version instead.

## 4. Artifacts and checksums

```sh
# After building release binaries into dist/<target>/
for target in x86_64-unknown-linux-musl aarch64-apple-darwin x86_64-pc-windows-msvc; do
  mkdir -p "stage/$target"
  cp "dist/$target/acme-cli" "stage/$target/" 2>/dev/null || cp "dist/$target/acme-cli.exe" "stage/$target/"
  cp README.md LICENSE "stage/$target/"
  tar -czf "acme-cli-v1.4.0-$target.tar.gz" -C "stage/$target" .
done
sha256sum acme-cli-v1.4.0-*.tar.gz > SHA256SUMS
```

- Name artifacts with tool, version, and target triple.
- Include license files in archives.
- Verify after upload by downloading and running `sha256sum -c SHA256SUMS`.
- `cargo-dist` automates archive creation, checksums and release workflow generation for binary projects.

Attestation (GitHub Actions release job):

```yaml
permissions:
  contents: write       # upload release assets
  id-token: write       # OIDC for attestation
  attestations: write
steps:
  - uses: actions/attest-build-provenance@<pinned-sha>
    with:
      subject-path: "acme-cli-v1.4.0-*.tar.gz"
```

Pin third-party actions by full commit SHA.

## 5. Credentials

| Method | Lifetime | Scope | Notes |
|--------|----------|-------|-------|
| crates.io trusted publishing (OIDC) | Short-lived, per job | Configured repo + workflow (+ environment) | Preferred; no stored secret |
| Scoped API token | Long-lived until revoked | Selected crates and endpoints | Store as CI secret; rotate |
| Unscoped API token | Long-lived | All crates of the owner | Avoid in CI |

Checklist:

- [ ] No token in repository files, workflow YAML literals, or logs.
- [ ] Release environment has protection rules (required reviewers) if available.
- [ ] Workflow `permissions` are minimal; `id-token: write` only in jobs that need OIDC.
- [ ] Publishing from forks or `pull_request_target` is not possible.

## 6. Failed release recovery

| Problem | Action |
|---------|--------|
| Publish failed before upload | Fix, rerun dry run, retry same version |
| Published with a bug | Publish a patch; yank the bad version if it harms users |
| Published secret | Rotate secret immediately; yanking does not remove it |
| Wrong tag pushed | Do not retag a published version; coordinate a corrective release |
| Missing artifact on GitHub Release | Upload the missing artifact and checksum; do not rebuild with different inputs silently |
| Partial workspace publish | Publish remaining crates in order; do not republish existing versions |
