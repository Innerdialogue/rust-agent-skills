# rust-agent-skills: agent instructions

## Purpose

This repository is the central hub and installer for 12 portable AI agent skills for Rust and Cargo work. It contains each skill's `SKILL.md` and `references/` folder under `skills/<name>/`, plus POSIX `sh` and PowerShell installers. The executable Cargo fixture suites live in each skill's standalone repository (`https://github.com/Innerdialogue/<name>`), not here.

## Repository layout

```
rust-agent-skills/
├── README.md                 # pitch, install commands, 12-skill table, verification, licence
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
    └── <name>/
        ├── SKILL.md          # copied verbatim from the standalone repository
        ├── references/       # copied verbatim from the standalone repository
        ├── LICENSE           # rust-safe-refactor only: Apache-2.0
        └── NOTICE            # rust-safe-refactor only: Apache-2.0 notice
```

## Verifying changes

```sh
sh scripts/verify.sh
```

The script validates all 12 `skills/<name>/SKILL.md` files and their YAML frontmatter, checks that `skills/` contains exactly the 12 expected skill folders, checks that `skills/rust-safe-refactor/LICENSE` and `NOTICE` exist, checks that every relative link in `llms.txt` resolves, syntax-checks `scripts/install.sh` with `sh -n` and `dash -n`, and runs `--list` and `--all --target <temporary directory>` to confirm all 12 skills install identically. It also checks that invalid skill names are rejected and that `--dry-run` writes nothing. It removes its temporary directory afterwards and exits non-zero on any failure.

## Rules for agents editing this hub

- Treat `skills/<name>/SKILL.md` and `skills/<name>/references/` as verbatim copies of the reviewed standalone repositories. Do not rewrite skill logic, wording, or frontmatter here; change the standalone repository first, then copy the files across unchanged.
- Keep the layout uniform: every skill lives at `skills/<name>/SKILL.md` with its `references/` folder, and the folder name must equal the frontmatter `name`.
- When adding or removing a skill, update the skill lists in `scripts/install.sh`, `scripts/install.ps1`, and `scripts/verify.sh`, plus the README skill table and `llms.txt`.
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
