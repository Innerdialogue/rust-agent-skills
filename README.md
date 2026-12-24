# rust-agent-skills

[![CI](https://github.com/Innerdialogue/rust-agent-skills/actions/workflows/ci.yml/badge.svg)](https://github.com/Innerdialogue/rust-agent-skills/actions/workflows/ci.yml)

A central hub of 12 portable AI agent skills for Rust and Cargo work, with one-command installers that copy any or all of them into the skills directory of Cursor, Claude Code, Codex, or any other path.

## Quick install

Clone this repository, then from its root:

```sh
# List the 12 skills
sh scripts/install.sh --list

# Install all 12 skills for Cursor (~/.cursor/skills, the default target)
sh scripts/install.sh --all

# Install selected skills for Claude Code (~/.claude/skills)
sh scripts/install.sh --target claude rust-systematic-debugging rust-tdd

# Install all 12 skills for Codex (~/.codex/skills)
sh scripts/install.sh --all --target codex

# Install into any directory, or preview without writing anything
sh scripts/install.sh --all --target ./my-skills
sh scripts/install.sh --all --target cursor --dry-run
```

On Windows (PowerShell):

```powershell
powershell -ExecutionPolicy Bypass -File scripts/install.ps1 -List
powershell -ExecutionPolicy Bypass -File scripts/install.ps1 -All
powershell -ExecutionPolicy Bypass -File scripts/install.ps1 -Target claude -Skills rust-systematic-debugging,rust-tdd
```

Each skill is copied as `skills/<name>/` into `<target>/<name>/`, keeping its `SKILL.md` and `references/` together. If `<target>/<name>/` already exists, it is replaced with the version from this repository. Skills can be named in full (`rust-systematic-debugging`), by short alias (`systematic-debugging`), or as `rust-tdd` for `rust-test-driven-development`. Unknown names and names containing path separators or `..` are refused. Run `sh scripts/install.sh --help` or `install.ps1 -Help` for all options.

You can also copy a `skills/<name>/` folder by hand into your agent's skills directory.

## Skills

| Skill | What it does | Licence | Standalone repo |
| --- | --- | --- | --- |
| [`rust-systematic-debugging`](skills/rust-systematic-debugging/SKILL.md) | Reproduce, isolate, and diagnose runtime misbehaviour (panics, failing or flaky tests, logic regressions, async hangs, suspected UB) with evidence before proposing a fix. | MIT | [rust-systematic-debugging](https://github.com/Innerdialogue/rust-systematic-debugging) |
| [`rust-codebase-architecture`](skills/rust-codebase-architecture/SKILL.md) | Audit a crate or workspace for shallow or leaky module and crate seams, produce an HTML deepening report, and refactor a chosen candidate while preserving behaviour. | MIT | [rust-codebase-architecture](https://github.com/Innerdialogue/rust-codebase-architecture) |
| [`rust-code-simplification`](skills/rust-code-simplification/SKILL.md) | Simplify working Rust code for clarity without changing behaviour: flatter control flow, readable iterators, fewer redundant clones and allocations. | MIT | [rust-code-simplification](https://github.com/Innerdialogue/rust-code-simplification) |
| [`rust-verification-before-completion`](skills/rust-verification-before-completion/SKILL.md) | Before claiming work is done, run fresh Cargo gates (tests, doc-tests, lints, formatting, docs, feature flags) and report each as Passed, Failed, or Not run. | MIT | [rust-verification-before-completion](https://github.com/Innerdialogue/rust-verification-before-completion) |
| [`rust-safe-refactor`](skills/rust-safe-refactor/SKILL.md) | Restructure crates or workspaces in small, reversible, Cargo-verified steps while preserving public APIs, auto-traits, drop order, error contracts, and behaviour. | Apache-2.0 (+ `NOTICE`) | [rust-safe-refactor](https://github.com/Innerdialogue/rust-safe-refactor) |
| [`rust-constraint-gates`](skills/rust-constraint-gates/SKILL.md) | Turn prose rules and recurring review findings into machine-enforced gates (lints, type-system invariants, crate boundaries, architecture tests) and ratchet them onto existing crates. | MIT | [rust-constraint-gates](https://github.com/Innerdialogue/rust-constraint-gates) |
| [`rust-receiving-code-review`](skills/rust-receiving-code-review/SKILL.md) | Classify review feedback, verify each claim with Cargo tools, check Rust regression traps, push back with evidence, and apply valid fixes one at a time. | MIT | [rust-receiving-code-review](https://github.com/Innerdialogue/rust-receiving-code-review) |
| [`rust-deprecation-migration`](skills/rust-deprecation-migration/SKILL.md) | Deprecate and migrate public APIs without silent semver breaks, using `#[deprecated]` notes, delegating shims, parity tests, and planned removal. | MIT | [rust-deprecation-migration](https://github.com/Innerdialogue/rust-deprecation-migration) |
| [`rust-finishing-a-branch`](skills/rust-finishing-a-branch/SKILL.md) | Run a fresh pre-handoff Cargo gate, audit the diff for Cargo and Git hygiene, and present merge, PR, keep, or discard options without force-pushing. | MIT | [rust-finishing-a-branch](https://github.com/Innerdialogue/rust-finishing-a-branch) |
| [`rust-dependency-upgrade`](skills/rust-dependency-upgrade/SKILL.md) | Plan and verify safe incremental dependency upgrades: inventory, risk triage, one breaking family at a time, fresh Cargo gates, and rollback rules. | MIT | [rust-dependency-upgrade](https://github.com/Innerdialogue/rust-dependency-upgrade) |
| [`rust-test-driven-development`](skills/rust-test-driven-development/SKILL.md) | Drive feature work and bug fixes with strict Red-Green-Refactor in Cargo, confirming each new test fails for the right reason before implementing. | MIT | [rust-test-driven-development](https://github.com/Innerdialogue/rust-test-driven-development) |
| [`rust-performance-optimization`](skills/rust-performance-optimization/SKILL.md) | Optimise measure-first in `--release` builds, using deterministic work metrics and keeping a change only when correctness holds and measured work drops. | MIT | [rust-performance-optimization](https://github.com/Innerdialogue/rust-performance-optimization) |

Each `SKILL.md` is copied verbatim from its standalone repository, together with its `references/` folder.

### Fixtures live in the standalone repositories

This hub ships the skill instructions and their references only. The executable Cargo fixture suites for each skill (and each skill's own `fixtures/verify.sh`) live in its standalone repository linked in the table above. Some skill files refer to `fixtures/` paths relative to the skill folder; those paths resolve in the standalone repository, not in this hub or in an installed copy. To run a skill's fixtures, clone its standalone repository and run `sh fixtures/verify.sh` there.

## Repository layout

```
rust-agent-skills/
├── README.md
├── AGENTS.md                 # instructions for coding agents editing this hub
├── llms.txt                  # machine-readable index of the skills and hub files
├── LICENSE                   # MIT licence for this repository
├── .gitignore
├── .github/workflows/ci.yml  # read-only CI running scripts/verify.sh
├── scripts/
│   ├── install.sh            # POSIX sh installer (macOS, Linux, Git Bash, WSL)
│   ├── install.ps1           # Windows PowerShell installer
│   └── verify.sh             # hub verification script
└── skills/
    ├── rust-systematic-debugging/
    │   ├── SKILL.md
    │   └── references/
    ├── ...                   # one folder per skill
    └── rust-safe-refactor/
        ├── SKILL.md
        ├── references/
        ├── LICENSE           # Apache-2.0 licence for this skill
        └── NOTICE            # Apache-2.0 attribution notice for this skill
```

## Prerequisites

- To install: a POSIX shell (`sh`, for example `dash` or `bash`) for `scripts/install.sh`, or Windows PowerShell for `scripts/install.ps1`.
- To use the skills: a coding agent that reads `SKILL.md` skill folders, and a Rust toolchain with `cargo` for the Cargo commands the skills describe.
- `git` to clone this repository (or download it as an archive).

## Verifying

From the repository root:

```sh
sh scripts/verify.sh
```

The script checks that all 12 `skills/<name>/SKILL.md` files exist with valid YAML frontmatter (`name` matching the folder, non-empty `description`), that `skills/rust-safe-refactor/LICENSE` and `NOTICE` are present, that every relative link in `llms.txt` resolves, that `scripts/install.sh` parses under `sh` and `dash`, and that `--list` and `--all --target <temporary directory>` install all 12 skills identically. It also checks that the installer rejects invalid names and that `--dry-run` writes nothing. It uses a temporary directory and removes it afterwards.

CI runs the same command on every push and pull request to `main` (see [`.github/workflows/ci.yml`](.github/workflows/ci.yml)).

## Tested Hosts

| Host | Status |
| --- | --- |
| Cursor | Not yet tested |
| Claude Code | Not yet tested |
| Codex | Not yet tested |
| Windows PowerShell (`scripts/install.ps1`) | Not yet tested |

The default target directories follow each host's documented user-level skills location; installing into them and loading the skills has not been tested end to end in any host. `scripts/install.sh` and `scripts/verify.sh` were run locally with `sh` and `dash` on Linux.

## Attribution and licence

This repository is licensed under the [MIT licence](LICENSE), `Copyright (c) 2026 innerdialogue`.

**Exception: `skills/rust-safe-refactor/` is licensed under Apache-2.0, not MIT.** Its [`LICENSE`](skills/rust-safe-refactor/LICENSE) (Apache License 2.0) and [`NOTICE`](skills/rust-safe-refactor/NOTICE) are included verbatim inside that folder, are copied along with the skill by the installers, and govern that skill. The `NOTICE` credits Caveman (https://github.com/JuliusBrussee/caveman), `skills/safe-refactor/SKILL.md`, Copyright 2026 Julius Brussee.

Most skills name their upstream source in an Attribution section of their `SKILL.md`. Summary:

| Skill | Upstream source |
| --- | --- |
| `rust-systematic-debugging` | Adapted from [obra/superpowers](https://github.com/obra/superpowers) (MIT, Jesse Vincent) |
| `rust-codebase-architecture` | Adapted from [mattpocock/skills](https://github.com/mattpocock/skills) (MIT, Matt Pocock) |
| `rust-code-simplification` | Adapted from [addyosmani/agent-skills](https://github.com/addyosmani/agent-skills) (MIT, Addy Osmani) |
| `rust-verification-before-completion` | Adapted from [obra/superpowers](https://github.com/obra/superpowers) (MIT, Jesse Vincent) |
| `rust-safe-refactor` | Adapted from [JuliusBrussee/caveman](https://github.com/JuliusBrussee/caveman) (Apache-2.0, Julius Brussee) |
| `rust-constraint-gates` | Inspired by [addyosmani/agent-skills](https://github.com/addyosmani/agent-skills) (MIT, Addy Osmani) |
| `rust-receiving-code-review` | Inspired by [obra/superpowers](https://github.com/obra/superpowers) (MIT, Jesse Vincent) |
| `rust-deprecation-migration` | Inspired by [addyosmani/agent-skills](https://github.com/addyosmani/agent-skills) (MIT, Addy Osmani) |
| `rust-finishing-a-branch` | Inspired by [obra/superpowers](https://github.com/obra/superpowers) (MIT, Jesse Vincent) |
| `rust-dependency-upgrade` | Inspired by [wshobson/agents](https://github.com/wshobson/agents) (MIT, Seth Hobson) |
| `rust-test-driven-development` | Inspired by [obra/superpowers](https://github.com/obra/superpowers) (MIT, Jesse Vincent) |
| `rust-performance-optimization` | Inspired by [addyosmani/agent-skills](https://github.com/addyosmani/agent-skills) (MIT, Addy Osmani) |
