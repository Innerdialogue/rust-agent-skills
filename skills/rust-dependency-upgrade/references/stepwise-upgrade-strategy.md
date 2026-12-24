# Stepwise Upgrade Strategy

## Order of work

1. Patch and minor updates first (`cargo update` within requirements), gated.
2. Then breaking upgrades, **one dependency family at a time**, lowest-risk first unless a security fix dictates otherwise.
3. `edition`, `resolver`, and MSRV bumps as separate steps.

A *family* is a set of crates that must move together: a crate and its derive/macro crate, a runtime and its companion crates, or several crates that share public types.

## Per-step loop

```text
baseline gates -> edit manifest -> targeted lockfile update -> migrate code/features -> gates -> checkpoint or roll back
```

1. **Edit the manifest.** In workspaces, change the single `[workspace.dependencies]` entry and make members use `dep.workspace = true`. This prevents members from drifting onto different majors (fixture pair B shows the drift).
2. **Update the lockfile deliberately.** `cargo update -p <crate>` or `--precise <version>`. Review the lockfile diff.
3. **Compile and read every error.** Do not batch unrelated fixes.
4. **Migrate callers.**
   - Renamed items: update paths; keep a thin internal alias if many call sites exist.
   - Changed signatures: adapt at the call site, not by weakening types.
   - Changed error types: if your crate promises specific error variants or messages, translate the new error at the boundary (fixture pair A maps a structured 2.x error back to the stable message).
   - `#[non_exhaustive]` enums/structs from the dependency: keep a wildcard arm.
   - Removed items: find the replacement in the migration guide; avoid vendoring unless justified.
5. **Migrate features.** See below.
6. **Run the gates** and compare with the baseline.

## Feature renames, splits, and removals

Feature changes are easy to miss because the default build may still work, or because Cargo fails at resolution time with a message that does not point at your `[features]` table.

Checklist:

- List the dependency's features before and after: `cargo metadata --no-deps --format-version 1` in the dependency, or its `Cargo.toml` `[features]`.
- Search your manifests for `dep/feature`, `dep?/feature`, and `features = [...]` entries naming the dependency.
- If a feature was **renamed**, update forwarding but consider keeping your own public feature name so downstream users are not broken (fixture pair C keeps `checksum` and forwards it to `digest`).
- If a feature was **split**, forward to **all** parts that reproduce the old behaviour. Forwarding to only one part can compile and pass `--no-default-features` while failing other legs (fixture pair C `partial-broken`).
- If a feature was **removed** or made default, check `default-features = false` users.
- Run the matrix: default, `--no-default-features`, `--all-features`, and each public feature individually; `cargo hack --feature-powerset` when installed.

## Bridging adapters

When a breaking dependency upgrade cannot be absorbed by call-site edits alone, add a small internal adapter module that exposes the old shape to the rest of your crate and translates to the new dependency. Remove the adapter in a later, separate cleanup step once all callers are migrated. The adapter must preserve observable behaviour, proven by the unchanged contract tests.

## Checkpoints

Keep each successful step separately revertible (a commit, or a saved copy of `Cargo.toml` and `Cargo.lock`). Do not squash unrelated upgrades together before the gates have run on each.
