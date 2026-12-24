# MSRV Policy and SemVer Decisions

## 1. Write the policy down

A usable README policy answers four questions:

1. What is the current MSRV? (Must match `rust-version`.)
2. How far back does the project support? (for example "stable and the previous N releases".)
3. In which release type may the MSRV increase? (minor only, or major only.)
4. Where are bumps announced? (changelog, release notes.)

Template (adapt the numbers):

```markdown
## Minimum supported Rust version

This crate supports Rust 1.75 and newer (`rust-version` in Cargo.toml).
The MSRV may be raised in minor releases; such changes are listed in the changelog.
Patch releases never raise the MSRV.
```

## 2. Minor vs major decision matrix

Cargo does not enforce a SemVer rule for `rust-version`. The crate's written promise decides first; ecosystem convention second.

| Situation | Usual classification | Notes |
|-----------|----------------------|-------|
| Policy: "MSRV may rise in minor releases" | Minor | Changelog entry required |
| Policy: "MSRV fixed within a major series" | Major | Honour the written promise |
| No policy, general-purpose library, modest bump | Minor (common convention) | Add a policy in the same change |
| No policy, users on pinned or embedded toolchains | Ask the maintainer | Impact depends on users |
| Any MSRV increase inside a patch release | Avoid | Patches are expected to be drop-in |
| Binary/application not consumed as a library | Internal decision | Still update CI and docs |
| Bump caused only by a dev-dependency | Usually avoidable | Limit or move the dev-dependency |
| Edition change to 2024 | At least the edition's floor (1.85) | Separate step from other changes |

`cargo-semver-checks` (if installed) can report `rust_version` increases in a library. Treat that as input to the decision, not the decision.

## 3. Choosing the target MSRV

- Tie it to a support window, not to the toolchain on the maintainer's machine.
- The effective floor is the maximum of your own code's needs and the dependency versions users actually resolve.
- Weigh simplifications unlocked by newer versions (for example `OnceLock` since 1.70, `LazyLock` since 1.80, `std::io::IsTerminal` since 1.70) against the support window.
- For workspaces, one shared MSRV is simpler than per-member floors unless members ship to very different audiences.

## 4. Bump checklist

- [ ] Reason recorded: dependency, language feature, or edition.
- [ ] SemVer level decided per policy; maintainer asked if no policy exists.
- [ ] `rust-version` updated (workspace: `[workspace.package]`).
- [ ] `clippy.toml` `msrv` updated, or confirmed absent.
- [ ] CI MSRV job toolchain pin updated.
- [ ] README MSRV text updated.
- [ ] Changelog states old and new MSRV.
- [ ] Gates run on the new pinned MSRV: `check`, `test`, `--no-default-features`, `--all-features`.
- [ ] Change isolated from unrelated upgrades.
