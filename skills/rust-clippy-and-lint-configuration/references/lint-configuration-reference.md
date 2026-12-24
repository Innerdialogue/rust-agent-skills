# Lint Configuration Reference

Companion to [`../SKILL.md`](../SKILL.md).

## 1. Version requirements

| Feature | Minimum Rust/Cargo |
|---------|--------------------|
| `[lints]` tables in `Cargo.toml` | 1.74 |
| `[workspace.lints]` inheritance | 1.74 |
| `#[expect(...)]` attribute | 1.81 |
| `reason = "..."` on lint attributes | 1.81 |

Crates with older MSRV can still configure lints through crate attributes and CI flags.

## 2. Manifest syntax

```toml
[lints.rust]
lint_name = "warn"
other_lint = { level = "deny", priority = 0 }

[lints.clippy]
lint_name = "allow"

[lints.rustdoc]
broken_intra_doc_links = "warn"
```

Workspace:

```toml
[workspace.lints.clippy]
lint_name = "warn"
```

```toml
# member
[lints]
workspace = true
```

Tool prefixes are the table names: `rust`, `clippy`, `rustdoc`. Do not prefix lint names with `clippy::` inside `[lints.clippy]`.

## 3. Levels

| Level | Effect | Overridable in source? |
|-------|--------|------------------------|
| `allow` | Silenced | — |
| `warn` | Warning | Yes, with `allow`/`expect` |
| `deny` | Error | Yes, unless forbidden |
| `forbid` | Error | No |

## 4. Priority

- Each lint entry has a `priority` (integer, default 0).
- Entries are applied from lowest to highest priority; later (higher) applications override earlier ones.
- Put groups at negative priority so individual settings at default priority override them.
- Nested groups: give broader groups lower priority than narrower groups, e.g. `all = -2`, `pedantic = -1`.

## 5. Clippy lint groups

| Group | Default | Notes |
|-------|---------|-------|
| `clippy::correctness` | deny | Must fix |
| `clippy::suspicious` | warn | Likely bugs |
| `clippy::style` | warn | Idiomatic style |
| `clippy::complexity` | warn | Simplifications |
| `clippy::perf` | warn | Performance |
| `clippy::pedantic` | allow | Strict; some false positives |
| `clippy::nursery` | allow | In development; may change |
| `clippy::restriction` | allow | Opt-in rules; internally contradictory as a group |
| `clippy::cargo` | allow | `Cargo.toml` checks |
| `clippy::all` | warn groups | correctness + suspicious + style + complexity + perf |

## 6. Common clippy.toml keys

| Key | Purpose |
|-----|---------|
| `msrv` | MSRV for MSRV-aware lints |
| `too-many-arguments-threshold` | Argument count limit |
| `type-complexity-threshold` | Type complexity limit |
| `cognitive-complexity-threshold` | Cognitive complexity limit |
| `allow-unwrap-in-tests` | Permit `unwrap` in tests for `unwrap_used` |
| `allow-expect-in-tests` | Permit `expect` in tests for `expect_used` |
| `allow-dbg-in-tests` | Permit `dbg!` in tests |
| `disallowed-methods` / `disallowed-types` | Ban specific APIs |
| `doc-valid-idents` | Words accepted by `doc_markdown` |

Check the Clippy documentation for the exact key names supported by your toolchain; keys evolve.

## 7. Interaction with command-line flags

- Command-line flags (`-W`, `-D`, `-A`) and `RUSTFLAGS` are applied on top of manifest configuration; CI can escalate warnings to errors with `-D warnings`.
- Source attributes override manifest levels except `forbid`.
