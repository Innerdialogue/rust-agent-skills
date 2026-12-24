# Lint Ratchet and Suppression

Companion to [`../SKILL.md`](../SKILL.md).

## 1. Ratchet procedure

```text
pick one lint/group
      |
      v
enable at "warn" in manifest
      |
      v
measure findings (cargo clippy --all-targets)
      |
      +--> fix in small commits grouped by lint
      |
      +--> intentional cases: #[expect(lint, reason = "...")]
      |
      v
zero findings -> enforce in CI (-D warnings)
      |
      v
next lint
```

Record progress in the PR description: lint name, initial count, remaining count, suppressions added with reasons.

## 2. Measuring findings

```sh
cargo clippy --workspace --all-targets --all-features --message-format=short 2>&1 | grep -c ': warning'
cargo clippy --workspace --all-targets -- -W clippy::pedantic 2>&1 | grep 'clippy::' | sort | uniq -c | sort -rn
```

The second command helps find which pedantic lints are noisiest before deciding what to allow.

## 3. expect vs allow

| Situation | Use |
|-----------|-----|
| Lint always fires at this location and suppression is intentional | `#[expect(lint, reason = "...")]` |
| Lint fires only on some targets, features, or cfg combinations | `#[allow(lint)]` with comment |
| MSRV < 1.81 | `#[allow(lint)]` with comment |
| Generated code | `#[allow]` on the generated module, documented |
| Suppression needed for the whole crate | Reconsider; if unavoidable, crate attribute with reason and tracking issue |

`unfulfilled_lint_expectations` is warn-by-default; treat it as a signal to delete stale `#[expect]`.

## 4. Suppression placement

- Prefer the smallest scope: expression > statement > item > module > crate.
- Put the `reason` in terms a future reader understands: why the lint is wrong here, or when it will be removed.
- Do not suppress lints in tests without checking `clippy.toml` test allowances first.

## 5. CI commands

```sh
cargo fmt --all --check
cargo clippy --workspace --all-targets --all-features -- -D warnings
RUSTDOCFLAGS="-D warnings" cargo doc --workspace --no-deps --all-features
```

Keep `-D warnings` in CI configuration, not in source, so published crates keep building on future compilers.

## 6. Review checklist

- [ ] Lint policy lives in `Cargo.toml` (`[lints]` or inherited `[workspace.lints]`).
- [ ] Groups have explicit negative priorities when combined with overrides.
- [ ] `restriction` not enabled as a group; `nursery` only as chosen individual lints.
- [ ] `pedantic` noise reviewed and allowed deliberately.
- [ ] No `#![deny(warnings)]` in library or binary source intended for publication.
- [ ] Suppressions use `#[expect]` with `reason` where MSRV allows.
- [ ] No new crate-wide `allow` without justification.
- [ ] `clippy.toml` thresholds consistent across the workspace; MSRV source of truth clear.
- [ ] CI runs Clippy with `--all-targets` and fails on warnings.
- [ ] `cargo clippy` run locally after the change; result reported honestly.
