# Release Planning

Companion to [`../SKILL.md`](../SKILL.md).

## 1. Version-bump decision flow

```text
Collect public changes since last release
        |
        v
Any change classified Major (see breaking-change-catalogue.md)?
   |                                   |
  no                                  yes
   |                                   |
Any new public API or deprecation?     Is the release allowed to break users now?
   |            |                         |                 |
  yes          no                        yes               no
   |            |                         |                 |
 minor        patch                breaking bump      postpone / hide behind
 (0.x: patch  (compatible)         (1.x: major,        feature, revert, or
  or minor)                         0.y: minor,        redesign as additive
                                    0.0.z: next patch)
```

Then:

1. Run `cargo-semver-checks check-release` if installed; reconcile findings with the manual classification.
2. Update `version` in `Cargo.toml` (or `[workspace.package]` for lockstep workspaces).
3. Update the changelog: "Breaking changes", "Deprecated", "Added", "Fixed", "MSRV".
4. Ensure deprecations from earlier releases that are now removed have migration notes.

## 2. Cargo requirement bands

| Requirement | Matches | Implication |
|-------------|---------|-------------|
| `"1.2.3"` / `"^1.2.3"` | `>=1.2.3, <2.0.0` | Major bump needed for breaks |
| `"0.3.2"` / `"^0.3.2"` | `>=0.3.2, <0.4.0` | `0.x` minor bump is breaking |
| `"0.0.3"` / `"^0.0.3"` | `>=0.0.3, <0.0.4` | Every `0.0.z` bump is breaking |
| `"~1.2.3"` | `>=1.2.3, <1.3.0` | Patch-only |
| `"=1.2.3"` | exactly `1.2.3` | Pinned |
| `">=1.2, <1.5"` | range | Explicit bounds |

## 3. Deprecation timeline

| Release | Action |
|---------|--------|
| `1.4.0` | Add replacement; mark old item `#[deprecated(since = "1.4.0", note = "use ... instead")]`; changelog "Deprecated" |
| `1.5.0` | Keep deprecated item working; mention upcoming removal in docs |
| `2.0.0` | Remove deprecated item; migration guide entry |

For `0.x` crates, removal happens at the next `0.y` minor bump.

## 4. Major release checklist

- [ ] All intended breaking changes collected; no avoidable serial majors.
- [ ] Every break listed in the changelog with before/after examples.
- [ ] Migration guide written (or changelog section) covering replacements for removed/renamed items.
- [ ] Previous major's last minor released with deprecations where feasible.
- [ ] MSRV decision for the new major documented.
- [ ] Public dependency majors reviewed; wrapped or documented.
- [ ] Feature set reviewed: removed/renamed features have aliases or migration notes.
- [ ] Workspace versioning policy applied (lockstep or independent).
- [ ] Downstream crates in the same workspace updated and building.

## 5. Dual-version compatibility ("semver trick")

Problem: crate `X` 1.x and `X` 2.x are different crates to the compiler. If library `A` uses `X` 1 types in its API and library `B` uses `X` 2 types, an application depending on both cannot pass values between them.

Pattern:

```toml
# X version 1.9.0 (released after 2.0.0 exists)
[dependencies]
x-next = { package = "x", version = "2" }
```

```rust
// in X 1.9.0: re-export the types from 2.x so both majors share one type identity
pub use x_next::SharedId;
pub use x_next::SharedError;
```

Constraints:

- Only types whose definitions can live unchanged in the new major can be shared this way.
- Adds a dependency edge from old to new; increases maintenance.
- Worth it mainly for widely shared "vocabulary" types (IDs, error types, core traits).
- Plan it before the ecosystem fragments; retrofitting after many crates adopt 2.x is harder.

## 6. Release report template

```text
Baseline: <crate> <last published version> (band: 0.0.z | 0.y.z | >=1)
Public changes:
  - <change> — <Minor|Patch|Major|Policy> — <reason>
Tooling:
  - cargo semver-checks check-release: Passed | Failed (<findings>) | Not run (<reason>)
  - cargo public-api diff: ... | Not run
  - downstream build: ... | Not run
Chosen bump: <old> -> <new>
Deprecations added: <list>
Changelog entries: <summary>
Open questions: <stop-rule items>
```
