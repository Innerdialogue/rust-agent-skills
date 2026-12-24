# deny.toml Baseline

Reference for [../SKILL.md](../SKILL.md). A starting point, not a universal policy. Configuration keys differ between `cargo-deny` releases; run `cargo deny --version` and `cargo deny check` after editing, and consult the version's documentation for exact key names.

## Baseline

```toml
# deny.toml

[graph]
# Audit every target the project ships, or restrict to shipped targets:
# targets = [{ triple = "x86_64-unknown-linux-gnu" }]
all-features = true

[advisories]
# Informational advisories: "deny", "warn", or "allow" depending on cargo-deny version support
yanked = "deny"
# Ignore specific advisories only with a reason recorded next to them
ignore = [
  # { id = "RUSTSEC-0000-0000", reason = "affected function is never called; re-review by <date>" },
]

[licenses]
allow = [
  "MIT",
  "Apache-2.0",
  "Apache-2.0 WITH LLVM-exception",
  "BSD-2-Clause",
  "BSD-3-Clause",
  "ISC",
  "Unicode-3.0",
  "Zlib",
]
confidence-threshold = 0.8
exceptions = [
  # { allow = ["MPL-2.0"], crate = "example-crate" },
]

[bans]
multiple-versions = "warn"   # "deny" once duplicates are cleaned up
wildcards = "deny"           # forbid version = "*" dependencies
deny = [
  # { crate = "example-unwanted", reason = "replaced by example-preferred" },
]
skip = [
  # { crate = "example-dup", version = "=1.2.3", reason = "upstream pins old major" },
]
skip-tree = [
  # { crate = "example-large", reason = "unavoidable duplicates beneath it" },
]

[sources]
unknown-registry = "deny"
unknown-git = "deny"
allow-registry = ["https://github.com/rust-lang/crates.io-index"]
allow-git = []

[sources.allow-org]
# github = ["example-org"]
```

## Section guide

| Section | Controls | Typical failure |
|---|---|---|
| `[graph]` | Which targets/features are considered | Findings from targets you never ship, or missed findings from disabled features |
| `[advisories]` | RustSec advisories, yanked crates, unmaintained/unsound handling | Vulnerable transitive crate |
| `[licenses]` | SPDX allowlist, per-crate exceptions, detection confidence | New dependency under an unreviewed licence |
| `[bans]` | Duplicate versions, wildcard requirements, specific crates | Two major versions of the same crate |
| `[sources]` | Allowed registries and git sources | Dependency pulled from an unapproved git URL |

## Exception hygiene

- One exception per finding, scoped to the crate or advisory ID.
- Record: reason, who approved (role, not a personal name needed), and review date.
- Re-check exceptions on each dependency upgrade; remove stale ones.
- Never ignore all advisories for a crate when only one advisory is understood.

## Private or vendored dependencies

- Workspace-internal crates often have no licence field. Configure `clarify` entries or mark them private according to your `cargo-deny` version's options, rather than allowing unknown licences globally.
- Path dependencies from outside the workspace should be reviewed like third-party code.

## Useful commands

```sh
cargo deny check
cargo deny check licenses
cargo deny check bans
cargo deny list                 # crates grouped by licence
cargo deny check --format json  # machine-readable output where supported
```
