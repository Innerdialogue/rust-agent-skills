# rust-agent-skills: agent instructions

## Purpose

This repository is the central hub, router, and installer for 100+ portable AI agent skills for Rust and Cargo work (105 skills organised into 11 categories: categories 1-10 hold 10 skills each, and category 11 holds 5 bonus skills): the `using-rust-agent-skills` router, 12 flagship workflow skills, and 92 focused domain skills. It contains each skill's `SKILL.md` and `references/` folder under `skills/<name>/`, plus POSIX `sh` and PowerShell installers. The executable Cargo fixture suites of the 12 flagship skills live in each skill's standalone repository (`https://github.com/Innerdialogue/<name>`), not here.

## Repository layout

```
rust-agent-skills/
├── README.md                 # pitch, install commands, 105 skills in 11 categories, verification, licence
├── AGENTS.md                 # this file
├── llms.txt                  # machine-readable index of the skills and hub files
├── LICENSE                   # MIT licence for this repository
├── .gitignore
├── .github/workflows/ci.yml  # read-only CI running scripts/verify.sh
├── scripts/
│   ├── install.sh            # POSIX sh installer (--list, --all, --target, --dry-run, --help)
│   ├── install.ps1           # Windows PowerShell installer (-List, -All, -Target, -DryRun, -Skills)
│   └── verify.sh             # hub verification script
└── skills/
    ├── using-rust-agent-skills/   # router: maps a task to the right skill(s)
    └── <name>/               # 105 skill folders in total
        ├── SKILL.md          # flagship skills: copied verbatim from the standalone repository
        ├── references/       # flagship skills: copied verbatim from the standalone repository
        ├── LICENSE           # rust-safe-refactor only: Apache-2.0
        └── NOTICE            # rust-safe-refactor only: Apache-2.0 notice
```

## Verifying changes

```sh
sh scripts/verify.sh
```

The script discovers every skill folder under `skills/`, checks that there are at least 105 and that each `skills/<name>/SKILL.md` has valid YAML frontmatter (`name` matching the folder, single-line non-empty `description`) and a `references/` folder, checks that every `references/` link in the skill files resolves, checks that `skills/rust-safe-refactor/LICENSE` and `NOTICE` exist, checks that every relative link in `README.md`, `AGENTS.md`, and `llms.txt` resolves and that `README.md` and `llms.txt` link every skill, syntax-checks `scripts/install.sh` with `sh -n` and `dash -n`, and runs `--list` and `--all --target <temporary directory>` to confirm every discovered skill installs identically. It also checks that invalid skill names are rejected, that the repository's own `skills/` directory is refused as a target, and that `--dry-run` writes nothing. It removes its temporary directory afterwards and exits non-zero on any failure.

## Rules for agents editing this hub

- Treat the 12 flagship `skills/<name>/SKILL.md` files and their `references/` folders as verbatim copies of the reviewed standalone repositories. Do not rewrite skill logic, wording, or frontmatter of any skill here; for a flagship skill, change the standalone repository first, then copy the files across unchanged.
- Keep the layout uniform: every skill lives at `skills/<name>/SKILL.md` with its `references/` folder, and the folder name must equal the frontmatter `name`.
- The installers and `scripts/verify.sh` discover skill folders under `skills/` automatically, so they need no per-skill list. When adding or removing a skill, still update the README skill tables, `llms.txt`, the router (`skills/using-rust-agent-skills/SKILL.md` and its `references/skill-catalog.md`), and any skill counts in the documentation; if the expected minimum changes, update `MIN_SKILLS` in `scripts/verify.sh`.
- Keep `scripts/install.sh` and `scripts/verify.sh` POSIX `sh` / `dash` compatible (no bashisms) and executable.
- Keep the installers safe: they must keep refusing unknown skill names and names containing path separators or `..`, and must not install into this repository's own `skills/` directory.
- Do not weaken `scripts/verify.sh` checks to make a run pass; fix the cause instead.
- Keep CI read-only: `.github/workflows/ci.yml` must keep `permissions: contents: read`, with no deploy steps, publishing, or secrets.
- Do not commit build output, `Cargo.lock`, or scratch files.

## Privacy and licence rules

- Use `Innerdialogue` / `innerdialogue` only for the owner or author; never add personal names, personal email addresses, or private URLs.
- Keep the root `LICENSE` (MIT, `Copyright (c) 2026 innerdialogue`) unchanged unless the owner decides otherwise.
- `skills/rust-safe-refactor/` is Apache-2.0: keep its `LICENSE` and `NOTICE` verbatim inside that folder, and keep the README note that explains this exception.
- Preserve the upstream attribution sections in each skill and in the README.
