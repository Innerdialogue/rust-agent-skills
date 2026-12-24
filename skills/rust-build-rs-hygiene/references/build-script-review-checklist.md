# Build Script Review Checklist

Companion to [`../SKILL.md`](../SKILL.md).

## 1. Necessity

- [ ] The script does something features, target `cfg`, or `include_str!`/`include_bytes!` cannot.
- [ ] Pre-generating code and committing it was considered (simpler for consumers, no build-time tool requirements).

## 2. Inputs and reruns

- [ ] Rerun strategy chosen deliberately (package watch vs explicit list).
- [ ] All read files, directories, and environment variables declared when using explicit lists.
- [ ] No watched path is missing during normal builds.
- [ ] `build.rs` listed when using explicit lists.

## 3. Outputs

- [ ] All writes go under `OUT_DIR`.
- [ ] No modification of `src/`, manifest, lockfile, or VCS state.
- [ ] Generated files included via `concat!(env!("OUT_DIR"), ...)`.
- [ ] Output rewritten only when content changes if it affects rebuild cascades.

## 4. Determinism and hermeticity

- [ ] No network access.
- [ ] No timestamps, randomness, or hostnames in output.
- [ ] Directory iteration sorted.
- [ ] No absolute host paths embedded in generated code unless required for linking and reproducible.
- [ ] External tools either vendored, pinned, or optional with clear errors when missing.
- [ ] Works with read-only source directories and vendored dependencies.

## 5. Native code

- [ ] `links` set when the package compiles/links a native library others must not duplicate.
- [ ] `cc`/`cmake` invocations pass target-appropriate flags; cross builds considered.
- [ ] Headers declared as rerun inputs.
- [ ] `bindgen` requirement (`libclang`) documented or bindings committed.
- [ ] Metadata passed to dependents uses `cargo::metadata=` and is documented.

## 6. cfg flags

- [ ] Every custom cfg emitted is declared with `cargo::rustc-check-cfg`.
- [ ] `cargo build` produces no `unexpected_cfgs` warnings.
- [ ] Custom cfgs documented for users if they affect public behaviour.

## 7. Compatibility

- [ ] Instruction prefix matches MSRV: `cargo::` needs Rust 1.77+, `rustc-check-cfg` needs Cargo 1.80+.
- [ ] Build-dependencies have compatible MSRV.

## 8. Troubleshooting commands

```sh
cargo build -v
cargo clean -p <crate> && cargo build -v
CARGO_LOG=cargo::core::compiler::fingerprint=info cargo build
cargo build --target <triple>          # cross-compilation check
cargo build --offline                  # offline check (after fetching deps)
```

## 9. Troubleshooting table

| Symptom | Check |
|---------|-------|
| "Dirty ...: the file `X` is missing" every build | Remove or create the watched path |
| Changes to a schema ignored | Schema not in rerun list while other rerun directives exist |
| Generated code fails with syntax errors on strings | Escape with `{:?}` when emitting literals |
| Different output on CI vs local | Timestamps, ordering, tool versions |
| `failed to run custom build command` | Run with `-v` to see script stderr; check `OUT_DIR` permissions |
| Link errors for native library | `rustc-link-lib`/`rustc-link-search` emitted; `links` conflicts |
