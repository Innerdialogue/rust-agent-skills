# CI Supply-Chain Gates

Reference for [../SKILL.md](../SKILL.md). Examples are generic; adapt names and versions to the project's CI system. Adding or changing CI configuration is a repository change that should follow normal review.

## Gate set

| Gate | Command | Runs on |
|---|---|---|
| Lockfile consistency | `cargo metadata --locked --format-version 1` | PRs, main |
| Build/test with locked deps | `cargo build --locked && cargo test --locked` | PRs, main |
| Advisory scan | `cargo audit --deny warnings` | PRs, main, schedule |
| Policy scan | `cargo deny check` | PRs, main, schedule |
| Unused dependencies (optional) | `cargo machete` | PRs |
| Audit attestations (optional) | `cargo vet` | PRs, main |

## Example workflow (GitHub Actions style)

```yaml
name: supply-chain
on:
  push:
    branches: [main]
  pull_request:
  schedule:
    - cron: "17 4 * * *"

jobs:
  locked:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: cargo metadata --locked --format-version 1 > /dev/null
      - run: cargo test --locked

  audit:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: cargo install cargo-audit --locked
      - run: cargo audit --deny warnings

  deny:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: cargo install cargo-deny --locked
      - run: cargo deny check
```

Pin third-party CI actions to reviewed versions or commit SHAs according to the organisation's policy.

## Scheduling

New advisories are published independently of code changes. A daily or weekly scheduled run catches vulnerabilities in lockfiles that nobody touched. Route scheduled failures to whoever triages dependencies.

## Caching

- Caching the Cargo registry speeds up installs of audit tools.
- If caching the advisory database, ensure scheduled runs refresh it; a stale cache can miss new advisories.

## Handling a CI failure

```text
1. Read the finding: advisory ID, crate, version, patched versions
2. Find the dependency path: cargo tree --locked -i <crate>
3. Try the fix: cargo update -p <crate>  (or bump the direct dependency)
4. If blocked: evaluate replacement, mitigation, or time-boxed exception
5. Re-run: cargo audit && cargo deny check && cargo test --locked
6. Record the disposition in the PR description or exception comment
```

## Dependency update automation

Automated update bots can open upgrade pull requests. Keep the audit gates required on those pull requests so upgrades cannot introduce new policy violations. Review changelogs for major upgrades; passing audits does not prove behavioural compatibility.

## Reproducibility extras

- Commit `Cargo.lock` for binaries and services.
- Use `cargo install <tool> --locked` so tool installs respect the tool's own lockfile.
- Pin the Rust toolchain (`rust-toolchain.toml`) when build reproducibility matters.
- For release builds, record `cargo metadata --locked` output or the lockfile hash with the artefact.
