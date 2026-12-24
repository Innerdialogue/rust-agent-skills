# Ratcheting Gates onto Existing Code and Avoiding Noise

A gate that fails on hundreds of existing lines gets disabled. Introduce gates so the build stays green on day one and only gets stricter.

## Rollout steps

1. **Measure the baseline.** Run the gate at `warn` level and count findings:
   ```sh
   cargo clippy --workspace --all-targets -- -W clippy::unwrap_used 2>&1 | grep -c 'clippy::unwrap_used'
   ```
   Record the count and date.
2. **Start scoped.** Enable the gate where code is already clean:
   - Module level: `#![deny(missing_docs)]` at the top of a clean module.
   - Crate level: one clean member sets `[lints.clippy] unwrap_used = "deny"` before the workspace does.
3. **Allow existing debt narrowly.** Prefer item-level `#[allow]` over module- or crate-level:
   ```rust
   #[allow(clippy::unwrap_used, reason = "baseline debt: tracked in ISSUE-123")]
   ```
   The `reason = "..."` key requires Rust 1.81+. Without it, put the tracking reference in a comment on the same line.
4. **Hold the line.** New or changed code must not add findings. A baseline count that grows is a failure even if the gate is still `warn`.
5. **Graduate.** When the count is zero, raise `warn` to `deny`. Do it in CI first (`cargo clippy -- -D clippy::unwrap_used`), then in `[lints]` so local runs match.
6. **Remove allowances** as debt is fixed; review remaining `#[allow]` entries periodically and expire temporary ones.

## CI-first graduation

For teams that want local builds lenient and CI strict:

- Manifest: lint at `warn`.
- CI: `cargo clippy --workspace --all-targets -- -D warnings` or a specific `-D clippy::...`.

Record which command is authoritative. Note that `-D warnings` also denies unrelated warnings, which may be intended or too broad.

## Avoiding low-signal gates

Do not adopt a gate if:

- It fires mostly on code the team considers fine (e.g. `clippy::indexing_slicing` in code that proves bounds first).
- It duplicates another gate (`clippy::panic` plus `unwrap_used` plus `expect_used`).
- It cannot be checked by a command everyone can run, and no `Not run` reporting exists.
- Its failures do not say what to change.
- It needs an optional tool that CI does not install.

Prefer a few gates tied to real, recurring findings over a large default list.

## Exceptions

Every suppression or exception records:

| Field | Example |
|-------|---------|
| Rule | `clippy::unwrap_used` |
| Location | `src/legacy/parser.rs:88` |
| Reason | Generated lookup table, index proven in range |
| Owner | handle of the person responsible |
| Expiry | date or issue that removes it |

Crate-wide `#![allow]` without these fields is a weakened gate, not an exception.

## Type-system gates on existing code

Type changes are migrations, not toggles:

1. Introduce the newtype or typestate alongside the old API.
2. Convert call sites incrementally.
3. Remove the old API once nothing uses it.
4. For published libraries, treat the removal as a breaking change and schedule it for the next major version.
