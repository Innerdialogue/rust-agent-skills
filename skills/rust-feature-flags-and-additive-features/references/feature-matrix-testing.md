# Feature Matrix Testing

Companion to [`../SKILL.md`](../SKILL.md).

## 1. Minimum matrix

| Leg | Command | Catches |
|-----|---------|---------|
| Default | `cargo check --all-targets` | Baseline breakage |
| No defaults | `cargo check --all-targets --no-default-features` | Code that silently relies on default features |
| All features | `cargo check --all-targets --all-features` | Conflicts between features, missing guards in optional code |
| Each feature alone | `cargo check --all-targets --no-default-features --features <f>` | A feature that depends on another feature or on defaults |
| Tests | `cargo test --all-features` and `cargo test --no-default-features` | Behaviour differences across configurations |
| Docs | `cargo doc --no-deps --all-features` | Broken intra-doc links to feature-gated items |

Workspace: repeat the legs per library member with `-p <member>`. A `--workspace` build unifies features across members and can hide missing guards.

## 2. With cargo-hack (optional)

```sh
cargo hack --version                                  # confirm installed; else report Not run
cargo hack check --each-feature --no-dev-deps
cargo hack check --feature-powerset --no-dev-deps
cargo hack check --feature-powerset --depth 2 --no-dev-deps   # for many features
cargo hack test --feature-powerset --no-dev-deps
```

Notes:

- `--no-dev-deps` excludes dev-dependencies from resolution so their features cannot mask missing `cfg` guards.
- Powerset size is 2^n combinations (including none and all). With more than about 8 features, prefer `--each-feature` plus `--depth 2`.
- With `--workspace`, cargo-hack checks each member; still verify published library members individually.

## 3. CI template

```yaml
# illustrative CI steps
- run: cargo check --workspace --all-targets
- run: cargo check --workspace --all-targets --no-default-features
- run: cargo check --workspace --all-targets --all-features
- run: cargo test --workspace --all-features
- run: cargo hack check --workspace --feature-powerset --no-dev-deps
  # requires: cargo install cargo-hack --locked
```

Add an MSRV job that runs the no-default and all-features legs on the declared `rust-version`, because optional dependencies can carry a higher MSRV than the core crate.

## 4. Downstream simulation

To check that a library member is not relying on features enabled by siblings:

```sh
cargo check -p <lib> --all-targets --no-default-features

# outside the workspace: a throwaway consumer sees the library as external users do
mkdir -p /tmp/acme-consumer && cd /tmp/acme-consumer && cargo init --quiet
# add: acme-core = { path = "/path/to/acme/crates/acme-core", default-features = false }
cargo check
```

## 5. Reporting format

| Leg | Command | Status |
|-----|---------|--------|
| Default | `cargo check --all-targets` | Passed / Failed / Not run |
| No defaults | `cargo check --all-targets --no-default-features` | Passed / Failed / Not run |
| All features | `cargo check --all-targets --all-features` | Passed / Failed / Not run |
| Each feature | `cargo check --no-default-features --features <f>` | List failures per feature |
| Powerset | `cargo hack check --feature-powerset --no-dev-deps` | Passed / Failed / Not run (cargo-hack missing) |

Report the exact failing feature combination from the compiler or cargo-hack output, not just "feature build failed".
