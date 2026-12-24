# Inventory and Risk Triage for Cargo Dependency Upgrades

## 1. Collect the inventory

| Source | What to record |
|--------|----------------|
| Root and member `Cargo.toml` | Direct dependencies, version requirements, `default-features`, enabled `features`, `optional` |
| `[workspace.dependencies]` | Central versions; members using `dep.workspace = true` vs members pinning their own version |
| `[patch]` / `[replace]` / git / path deps | Overrides that can hide the registry version actually intended |
| `[features]` | Forwarding entries `dep/feature`, `dep?/feature`, `default = [...]` |
| `resolver` | `"1"`, `"2"` (edition 2021 default), `"3"` (MSRV-aware resolver, Cargo 1.84+) |
| `edition`, `rust-version` | Keep changes to these separate from dependency bumps |
| `Cargo.lock` | Exact resolved versions; libraries may or may not commit it, binaries/workspaces usually do |

Useful commands (offline-safe when the registry cache is warm; otherwise note `Not run`):

```sh
cargo metadata --format-version 1 > /tmp/metadata.json   # resolved graph incl. features
cargo tree                                              # full tree
cargo tree -d                                           # only duplicated packages
cargo tree -i <crate>                                   # who depends on <crate> (inverse tree)
cargo tree -e features -i <crate>                       # which features are enabled and by whom
```

## 2. Diff the lockfile

After a change, compare `Cargo.lock` before and after. Look for:

- The intended package moving versions.
- **Unintended transitive bumps** (a `cargo update` without `-p` moves everything compatible).
- A package appearing **twice** at incompatible versions.
- Packages disappearing or new dependencies being pulled in (often a default-feature change).

Targeted updates:

```sh
cargo update -p serde                    # newest compatible with the manifest requirement
cargo update -p serde --precise 1.0.210  # exact version
cargo update -p old_name                 # after renaming a dependency in Cargo.toml
```

## 3. Semver classification in Cargo

- `^1.2.3` (default) accepts `>=1.2.3 <2.0.0`.
- For `0.x`, `^0.3.1` accepts `>=0.3.1 <0.4.0`: a `0.x` minor bump is breaking.
- For `0.0.x`, only the exact patch is compatible.
- `cargo update` never crosses the manifest requirement; a major upgrade requires editing `Cargo.toml`.

## 4. Risk factors

### MSRV (`rust-version`)

Dependencies increasingly raise their MSRV in minor releases. Check the dependency's `rust-version` and changelog. Resolver `"3"` prefers versions compatible with your `rust-version`, but an explicit major bump can still require a newer compiler. Verify with the project's MSRV toolchain (`cargo +<msrv> check --workspace --all-targets`) or `cargo msrv` when installed.

### Feature unification

Cargo builds each version of a crate once with the **union** of features requested anywhere in the graph. Consequences:

- Adding a dependency that enables `dep/std` can change behaviour of `dep` for your crate.
- `--no-default-features` on your crate does not disable defaults another dependency enables.
- Resolver `"2"` stops unifying features across build-dependencies, proc-macros, dev-dependencies (when building non-test targets), and target-specific dependencies. Resolver `"1"` unifies all of them. Changing the resolver is its own step.

### Diamond dependencies and duplicates (`cargo tree -d`)

A diamond occurs when two dependencies (or two workspace members) need incompatible versions of the same crate. Cargo links both. If a type from that crate crosses the boundary between them, rustc fails:

```text
error[E0308]: mismatched types
  expected `codec::Token`, found a different `codec::Token`
note: two different versions of crate `codec` are being used; two types coming from two different versions of the same crate are different types even if they look the same
```

Even without a compile error, duplicates increase binary size and can split global state or trait implementations. `cargo tree -d` exits 0 whether or not duplicates exist, so judge it by its output and compare with the baseline.

Workspace note: a workspace cannot contain two **members** with the same package name. Two versions of one package can still appear in a workspace graph through path dependencies that are not members (for example listed in `exclude`), or through registry dependencies. See fixture pair B.

### Public-dependency re-export breaks

If a type from dependency `D` appears in your public API — as a function argument or return type, a public field, a trait bound, an associated type, or via `pub use D::...` — then `D` is a public dependency. Upgrading `D` across a breaking version is a breaking change for your downstream users, even if your own code compiles. Options:

- Keep the old major until a planned major release of your crate.
- Hide the dependency type behind your own wrapper/newtype.
- Use `cargo semver-checks` (optional, when installed) to detect public API breaks.

## 5. Triage output

Produce a short table before upgrading:

| Dependency | From -> To | Kind | Family | MSRV impact | Features touched | Public API exposure | Duplicates risk | Order |
|------------|-----------|------|--------|-------------|------------------|---------------------|-----------------|-------|
