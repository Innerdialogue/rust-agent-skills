---
name: rust-supply-chain-and-cargo-audit
description: Audit Rust crate dependencies for known vulnerabilities, yanked or unmaintained crates, licence problems, duplicate versions, and untrusted sources with cargo-audit and cargo-deny. Use when reviewing Cargo.toml or Cargo.lock changes, adding or upgrading dependencies, setting up CI supply-chain gates with --locked, responding to a RustSec advisory, writing deny.toml policies, or assessing build.rs and proc-macro risk with tools such as cargo-vet or cargo-geiger.
---

# Rust Supply Chain and Cargo Audit

## Overview

Every crate in `Cargo.lock` is code that compiles into, or runs during the build of, your artefact. Supply-chain work means knowing what is in that graph, checking it against advisory databases and policy, keeping builds reproducible, and reducing the amount of third-party code that gets to run. `cargo-audit` checks the lockfile against the RustSec advisory database. `cargo-deny` adds policy: advisories, licence allowlists, banned or duplicated crates, and allowed sources.

**Core principle:** audit the resolved graph, not just direct dependencies, and make policy enforceable in CI instead of relying on memory.

## When to Use

- A dependency is added, upgraded, or replaced, or `Cargo.lock` changes in a diff.
- Setting up or fixing CI checks for vulnerabilities, licences, or dependency policy.
- A RustSec advisory, yanked crate, or unmaintained warning appears for something in the graph.
- Preparing a release of a binary or service and needing a locked, reproducible dependency set.
- Reviewing `build.rs` scripts or proc-macro crates that execute code at build time.
- Reducing transitive dependencies or default features to shrink the trusted code base.

**When NOT to use:**

- Reviewing your own first-party code for logic bugs; use code review and testing workflows.
- Upgrading dependencies for features or performance with no policy or security question; use a dependency-upgrade workflow, then run these audits.
- Auditing deployed infrastructure or container images beyond the Rust dependency graph.

## Workflow

```text
1. INVENTORY -> list the resolved graph: cargo metadata / cargo tree; note lockfile presence
2. AUDIT     -> cargo audit (RustSec advisories, yanked); record findings with IDs
3. POLICY    -> cargo deny check (advisories, bans, licenses, sources) against deny.toml
4. TRIAGE    -> classify each finding: upgrade, replace, mitigate, or documented exception
5. MINIMISE  -> remove unused deps, disable unneeded default features, deduplicate versions
6. BUILD RISK-> review build.rs and proc-macro crates; consider cargo-vet / cargo-geiger
7. GATE      -> enforce in CI with --locked and scheduled advisory re-checks
```

### 1. Inventory

```sh
cargo metadata --locked --format-version 1 > /dev/null   # fails if lockfile is missing/out of date with --locked
cargo tree --locked                                      # full resolved graph
cargo tree --locked -d                                   # duplicated versions
cargo tree --locked -e features                          # features enabled per crate
cargo tree --locked -i <crate>                           # who depends on <crate>
```

For binaries, services, and applications, commit `Cargo.lock`. For published libraries the lockfile is usually not shipped to consumers, but keeping one in the repository still makes CI reproducible; follow the project's convention.

### 2. Audit with cargo-audit

```sh
cargo install cargo-audit --locked     # if missing
cargo audit                            # fetches the advisory DB and checks Cargo.lock
cargo audit --deny warnings            # also fail on unmaintained/unsound/notice warnings
cargo audit --json > audit.json        # machine-readable for CI artefacts
cargo audit fix                        # proposes/updates vulnerable deps where possible; review the diff
```

Read each finding:

| Field | Meaning |
|---|---|
| Advisory ID (`RUSTSEC-...`) | Stable identifier to cite in triage notes |
| Crate and version | Which resolved package is affected |
| Patched versions | Versions that fix it, if any |
| Category | Vulnerability, or informational: unmaintained, unsound, yanked notice |
| Dependency path | From `cargo tree -i <crate>`; shows whether it is direct or transitive |

Informational warnings are not all equal. An unmaintained build-dependency matters less than an unsound crate on a network-facing path, but record both.

### 3. Policy with cargo-deny

```sh
cargo install cargo-deny --locked       # if missing
cargo deny init                         # writes a commented deny.toml; replace with project policy
cargo deny check                        # all checks
cargo deny check advisories bans licenses sources
cargo deny list                         # licence overview of the graph
```

A minimal policy skeleton (adjust to the project; see the reference for a fuller baseline):

```toml
# deny.toml
[advisories]
yanked = "deny"

[licenses]
allow = ["MIT", "Apache-2.0", "BSD-2-Clause", "BSD-3-Clause", "ISC", "Unicode-3.0", "Zlib"]
confidence-threshold = 0.8

[bans]
multiple-versions = "warn"
wildcards = "deny"

[sources]
unknown-registry = "deny"
unknown-git = "deny"
allow-registry = ["https://github.com/rust-lang/crates.io-index"]
```

Notes:

- `cargo-deny` configuration keys change between releases. Check `cargo deny --version` and validate the file (`cargo deny check`) before committing.
- Licence allowlists are policy decisions. Do not add a licence to the allowlist just to make CI pass; escalate to whoever owns licensing decisions.
- Use per-crate exceptions (`exceptions` in `[licenses]`, `skip`/`ignore` lists elsewhere) with a written reason and, where possible, an expiry or review date.

Baseline: [references/deny-toml-baseline.md](references/deny-toml-baseline.md).

### 4. Triage findings

| Finding | Preferred action | If not possible |
|---|---|---|
| Vulnerability with patched version | Upgrade (`cargo update -p <crate>` or bump requirement) | Replace crate; or document mitigation if the vulnerable code is unreachable |
| Vulnerability, no patch | Replace or remove the dependency | Vendor a fix only with review; document risk acceptance |
| Yanked crate | Update to a non-yanked version | Pin explanation if the yanked version is required temporarily |
| Unmaintained crate | Plan migration to a maintained alternative | Record acceptance and re-review date |
| Unsound crate | Check whether your usage hits the unsound API | Upgrade/replace |
| Duplicate versions | Unify if semver allows | Accept and record if upstream constraints prevent it |
| Licence not allowed | Replace crate or get policy decision | Documented exception by the policy owner |

Verify after each change:

```sh
cargo update -p <crate>
cargo audit
cargo deny check
cargo test --locked
```

### 5. Minimise the graph

```toml
# Before
[dependencies]
tokio = { version = "1", features = ["full"] }
regex = "1"

# After: only features the code uses
[dependencies]
tokio = { version = "1", features = ["rt-multi-thread", "macros", "net", "sync", "time"] }
regex = { version = "1", default-features = false, features = ["std", "perf"] }
```

Rules:

- Remove unused dependencies. Tools such as `cargo-machete` or `cargo-udeps` help; confirm by building and testing.
- Disable default features only after checking what they enable; some defaults affect correctness.
- Deduplicate versions where semver allows; duplicates increase code size and audit surface.
- Prefer well-maintained crates with active releases when choosing between equivalents, and record why.

### 6. Build-time code risk

`build.rs` scripts and proc-macro crates run on the build machine with the developer's or CI runner's permissions. They can read files, access the network, or execute programs.

```sh
cargo tree --locked -e normal,build      # include build-dependencies
# find build scripts and proc-macro crates in the graph
cargo metadata --locked --format-version 1 | grep -o '"proc-macro"' | wc -l
```

Review checklist for a new build-dependency or proc-macro:

- Does it download anything at build time? Builds should be reproducible and offline-capable where possible.
- Does it execute external tools? Which, and from where?
- Is it maintained, widely used, and pinned via the lockfile?
- Could it be replaced by a normal dependency or generated code checked into the repo?

Additional tooling (overview):

| Tool | What it tells you | Limits |
|---|---|---|
| `cargo-vet` | Records which crate versions have been audited by your organisation or trusted importers | Requires ongoing human review effort |
| `cargo-geiger` | Counts `unsafe` usage in the graph | `unsafe` count is a risk signal, not a vulnerability verdict |
| `cargo-crev` | Decentralised code review attestations | Depends on reviewer coverage |

Treat these as inputs to review, not automatic approvals.

### 7. Gate in CI

```sh
cargo build --locked
cargo test --locked
cargo audit --deny warnings
cargo deny check
```

- Use `--locked` for binaries and services so CI fails if `Cargo.lock` is stale rather than silently resolving new versions.
- Run advisory checks on a schedule as well as on pull requests; new advisories appear for unchanged lockfiles.
- Cache advisory databases carefully; stale caches can hide new advisories.
- Fail the build on policy violations; do not let warnings accumulate unnoticed.

CI examples: [references/ci-supply-chain-gates.md](references/ci-supply-chain-gates.md).

## Anti-patterns

- Auditing only direct dependencies and ignoring the transitive graph.
- Committing `deny.toml` exceptions without reasons, so nobody knows why a finding is ignored.
- Adding licences to an allowlist to turn CI green.
- Running CI without `--locked`, letting dependency resolution drift between builds.
- Running audits only on pull requests, missing advisories published later.
- Treating `cargo-geiger` unsafe counts as proof of vulnerability or safety.
- Disabling default features blindly and changing runtime behaviour.
- Ignoring yanked or unmaintained warnings because "it still builds".
- Trusting `build.rs` or proc-macro crates without checking what they do at build time.

## Stop Rules

- **Stop and escalate** licence decisions to the project's policy owner; do not decide licence acceptability yourself.
- **Stop and report** a vulnerability with no available fix and no safe replacement, with the dependency path and exposure assessment.
- **Do not** publish, push, or open pull requests as part of an audit unless explicitly asked.
- **Do not** vendor or patch third-party crate source without review and approval.
- **Do not** suppress advisories globally; scope ignores to specific advisory IDs with reasons.
- **Stop** when audits and policy checks pass or every remaining finding has a documented, approved disposition, and CI enforces the gates.

## Verification Checklist

- [ ] Resolved graph inventoried, including build-dependencies
- [ ] `Cargo.lock` committed for binaries/services; CI uses `--locked`
- [ ] `cargo audit` run; findings recorded with advisory IDs and dependency paths
- [ ] `cargo deny check` run against project `deny.toml`
- [ ] Each finding triaged: fixed, replaced, mitigated, or approved exception with reason
- [ ] Unused dependencies and unneeded features removed where safe
- [ ] Duplicate versions reviewed
- [ ] New `build.rs` / proc-macro dependencies reviewed
- [ ] `cargo test --locked` passes after dependency changes
- [ ] Scheduled advisory re-checks configured
