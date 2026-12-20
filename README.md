# rust-agent-skills

A collection of portable AI agent skills for working with Rust. Each skill is a self-contained folder with a `SKILL.md` that tells an assistant how to approach one kind of Rust task, plus any references and fixtures it needs.

## Skills

| Skill | Folder | Status |
| --- | --- | --- |
| `rust-systematic-debugging` | [`rust-systematic-debugging/`](rust-systematic-debugging/SKILL.md) | Reviewed skill for systematic runtime debugging and bug diagnosis (panics, failing/flaky tests, regressions, async hangs, `unsafe`/Miri workflows), with a playbook and executable Rust fixtures. |
| `rust-compiler-fix` | [`rust-compiler-fix/`](rust-compiler-fix/SKILL.md) | Scaffold placeholder (pending review). |
| `rust-code-review` | [`rust-code-review/`](rust-code-review/SKILL.md) | Scaffold placeholder (pending review). |

The scaffold placeholders contain no skill instructions yet. Do not use them as-is.

## Repository layout

```
rust-agent-skills/
├── README.md
├── LICENSE
├── .gitignore
├── rust-systematic-debugging/
│   ├── SKILL.md
│   ├── references/       # rust-debugging-playbook.md
│   └── fixtures/         # Rust fixture crates, verify.sh, pasted-input example
├── rust-compiler-fix/
│   ├── SKILL.md          # scaffold placeholder
│   ├── fixtures/         # placeholder
│   └── references/       # placeholder
└── rust-code-review/
    ├── SKILL.md          # scaffold placeholder
    ├── fixtures/         # placeholder
    └── references/       # placeholder
```

## Usage

1. Choose the skill folder for the task, for example `rust-systematic-debugging/`.
2. Make it available to your agent by either pointing the agent at the folder's `SKILL.md`, or copying the whole skill folder into your agent's skills directory.
3. Describe the Rust problem. The skill's `SKILL.md` lists when it applies and when another skill should be used instead.

Keep each skill folder intact, because `SKILL.md` links to files in its `references/` and `fixtures/` folders.

## Prerequisites

- A Rust toolchain with `cargo`, needed to run the fixture crates.
- A POSIX shell (`sh`) to run the fixture verification script.
- `git` is optional and only used by some debugging steps described in the skill.

The fixtures were tested with `rustc 1.85.1` / `cargo 1.85.1`.

## Running the fixture tests

From the repository root:

```sh
sh rust-systematic-debugging/fixtures/verify.sh
```

The script runs `cargo test` in each fixture crate, checks the exit codes and expected messages, and removes build output afterwards. The `failing/` crates are intentional reproductions: they are expected to fail (`cargo test` exits 101), and the script passes only if they fail exactly as designed. The matching `fixed/` crates are expected to pass (exit 0). Expected failures are therefore verified separately from passing fixes.

Individual fixture commands and their expected results are listed in [`rust-systematic-debugging/fixtures/README.md`](rust-systematic-debugging/fixtures/README.md).

The pasted-input fixture (`c-pasted-no-tool/`) is a manual/agent output check and is not run by `verify.sh`. Flaky tests, async hangs and `unsafe`/Miri workflows are described in the skill but have no executable fixture yet.

The scaffold folders `rust-compiler-fix/` and `rust-code-review/` have no fixtures to run yet.

## Tested Hosts

Cross-host assistant testing: **Not yet tested**.

The `rust-systematic-debugging` fixtures were verified locally with `rustc 1.85.1` / `cargo 1.85.1`. No assistant-level evaluation or benchmark of the skill has been run.

## Licence

[MIT](LICENSE)
