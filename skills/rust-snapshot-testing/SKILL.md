---
name: rust-snapshot-testing
description: Write clean, reviewable snapshot tests in Rust with insta — choose inline vs file snapshots deliberately, redact non-deterministic fields (timestamps, UUIDs, temp paths, map order), avoid giant brittle snapshots, and enforce INSTA_UPDATE=no in CI. Use when testing formatted output, CLI stdout/stderr, serialized JSON/YAML/HTML, error messages, or compiler/AST diagnostics.
---

# Rust Snapshot Testing

Snapshot testing with `insta` locks complex structured or formatted outputs (CLI output, JSON/YAML payloads, SQL queries, rendered templates, error diagnostics) against reviewed golden expectations without writing dozens of brittle hand-maintained `assert_eq!` blocks.

## When to Use (and When Not To)

**Use when:**
- Testing human-readable output: CLI help/tables, diagnostic messages, formatted reports, rendered HTML/Markdown, generated code or SQL.
- Testing rich structured payloads (JSON, TOML, ASTs) where you want diff-based review of exact shape and field names.
- Characterizing legacy output before refactoring so unintended formatting regressions surface immediately.

**Do not use when:**
- A single scalar or boolean invariant is being tested — `assert_eq!(count, 3)` is clearer and faster to read than a snapshot.
- Output contains huge binary blobs, multi-megabyte dumps, or volatile noise you cannot redact deterministically.
- You are trying to avoid thinking about what the output *should* be (blindly accepting snapshots turns bugs into golden files).

## Core Rules

1. **Choose inline snapshots for small outputs, file snapshots for large ones.** Use `insta::assert_snapshot!(out, @"...")` (or `assert_json_snapshot!` / `assert_debug_snapshot!`) for short outputs (<= ~15 lines) so reviewers read test and expectation together. Use file snapshots only for larger structured outputs.
2. **Redact every non-deterministic field.** Timestamps, UUIDs, random tokens, PIDs, ephemeral ports, and absolute temp-dir paths must be redacted via `insta` redactions or filters so snapshots are 100% deterministic across machines and OSes.
3. **Sort unordered collections before snapshotting.** `HashMap` and `HashSet` iterate in randomized order. Use `insta::assert_json_snapshot!` (with `serde_json` or `.sorted_redaction()`) or convert to `BTreeMap`/`BTreeSet` before snapshotting.
4. **Keep snapshots focused and small.** Snapshot the specific struct, error message, or rendered fragment under test — never dump an entire application state tree into one 500-line snapshot.
5. **Review every snapshot diff like production code.** Run `cargo insta review` locally; never blindly run `cargo insta accept` without inspecting every changed line.
6. **Lock CI with `INSTA_UPDATE=no`.** Ensure CI fails on any snapshot mismatch or unreviewed `.snap.new` file rather than silently updating snapshots.

## Before / After

### Bad: giant unredacted debug dump with unstable UUID, timestamp, and `HashMap` order

```rust
#[test]
fn test_create_order() {
    let resp = create_order("widget", 2);
    // Flaky: id is a random UUID, created_at is Utc::now(), metadata is a HashMap!
    insta::assert_debug_snapshot!(resp);
}
```

### Good: JSON snapshot with redactions and deterministic sorting

```rust
#[test]
fn create_order_response_shape() {
    let resp = create_order("widget", 2);

    insta::assert_json_snapshot!(resp, {
        ".id" => "[uuid]",
        ".created_at" => "[timestamp]",
        ".metadata" => insta::sorted_redaction(),
    });
}
```

### Inline Snapshot Example (Preferred for Short Outputs)

```rust
#[test]
fn format_validation_error() {
    let err = validate_port("99999").unwrap_err();
    insta::assert_snapshot!(err.to_string(), @"invalid port '99999': must be between 1 and 65535");
}
```

### Cargo Setup

```toml
[dev-dependencies]
insta = { version = "1", features = ["json", "redactions"] }
```

## Common Anti-Patterns

- **Blind `cargo insta accept`.** Accepting diffs without reading them cements bugs into the test suite.
- **Snapshotting raw `Debug` output of third-party types.** Upstream minor releases can change `Debug` formatting and break your snapshots; serialize your own DTO or format explicitly.
- **Leaving `.snap.new` files untracked in the repository.** Clean them up via `cargo insta review` or `cargo insta reject` and add `*.snap.new` to `.gitignore`.
- **Huge catch-all snapshots.** A 400-line snapshot fails on every unrelated tweak, training developers to rubber-stamp updates.
- **Platform-specific path separators or line endings.** Normalize Windows `\` paths or use `insta` regex filters when snapshotting filesystem paths.

## Stop Rules

- **Stop and replace with explicit assertions** if a snapshot changes on almost every unrelated PR — the snapshot is coupled to incidental detail rather than a stable contract.
- **Stop and add a redaction or filter** if a snapshot passes locally but fails on another machine or in CI — never "fix" it by weakening the test or ignoring it.
- **Stop and inspect the production code** before accepting a snapshot diff you did not expect to change.

## References

- [references/redactions-and-filters.md](references/redactions-and-filters.md) — Redacting timestamps, UUIDs, temp paths, and unordered maps with `assert_json_snapshot!` and `with_settings!`.
- [references/review-and-ci-workflow.md](references/review-and-ci-workflow.md) — `cargo-insta` commands, inline vs file snapshots, CI environment variables, and snapshot hygiene.
