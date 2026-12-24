# Build Script Directives

Companion to [`../SKILL.md`](../SKILL.md).

## 1. Instruction syntax

Build scripts communicate with Cargo by printing lines to stdout. Since Rust 1.77, instructions use the `cargo::` prefix; the older `cargo:` prefix remains accepted.

| Instruction | Purpose | Notes |
|-------------|---------|-------|
| `cargo::rerun-if-changed=PATH` | Rerun when PATH changes | Any rerun-if-* disables default package watch |
| `cargo::rerun-if-env-changed=VAR` | Rerun when VAR changes | |
| `cargo::rustc-cfg=KEY` / `KEY="value"` | Set a cfg for the crate | Declare with check-cfg |
| `cargo::rustc-check-cfg=CHECK_CFG` | Declare expected cfgs | Cargo 1.80+ |
| `cargo::rustc-env=VAR=VALUE` | Set env var for crate compilation (`env!`) | |
| `cargo::rustc-link-lib=[KIND=]NAME` | Link a native library | `KIND`: `static`, `dylib`, `framework` |
| `cargo::rustc-link-search=[KIND=]PATH` | Add library search path | |
| `cargo::rustc-link-arg=FLAG` | Pass flag to linker (bins, examples, tests, cdylib) | Scope variants exist (`-bins`, `-cdylib`) |
| `cargo::rustc-cdylib-link-arg=FLAG` | Linker flag for cdylib | |
| `cargo::warning=MESSAGE` | Show a warning | Prefer actionable messages |
| `cargo::metadata=KEY=VALUE` | Expose metadata to dependents via `links` | Read as `DEP_<LINKS>_<KEY>` |
| `cargo::error=MESSAGE` | Fail the build with a message | Cargo 1.84+; otherwise `panic!`/exit non-zero |

Printing lines that do not start with `cargo::` or `cargo:` is ignored by Cargo (older Cargo warned).

## 2. Rerun semantics

```text
No rerun-if-* emitted?
  yes -> rerun if any file in the package changed (package-wide watch)
  no  -> rerun only if a listed path or env var changed,
         a listed path is missing, or build script outputs are missing
```

Checklist:

- [ ] Decide explicitly: rely on package-wide watch (small crate, simple script) or list inputs.
- [ ] If listing, include `build.rs` itself.
- [ ] Include every file read: sources, headers, schemas, templates, data.
- [ ] Include every environment variable read (`env::var`).
- [ ] Do not list paths that may not exist unless the absence is itself meaningful.

## 3. Environment variables Cargo sets for build scripts

| Variable | Meaning |
|----------|---------|
| `OUT_DIR` | Directory for all output files |
| `CARGO_MANIFEST_DIR` | Package directory |
| `TARGET` | Target triple being compiled for |
| `HOST` | Host triple |
| `OPT_LEVEL`, `DEBUG`, `PROFILE` | Build profile info |
| `NUM_JOBS` | Parallelism |
| `CARGO_CFG_TARGET_OS`, `CARGO_CFG_TARGET_ARCH`, `CARGO_CFG_TARGET_FAMILY`, `CARGO_CFG_TARGET_ENV`, ... | Target cfg values |
| `CARGO_FEATURE_<FEATURE>` | Set when the feature is enabled (uppercased, `-` -> `_`) |
| `DEP_<LINKS>_<KEY>` | Metadata from a direct dependency's build script with `links` |
| `RUSTC`, `RUSTDOC` | Paths to the compiler/rustdoc |

Reading any of these that can change between builds should be paired with appropriate rerun directives when the script lists inputs; Cargo tracks some profile/target info itself, but explicit declarations are clearer.

## 4. check-cfg syntax

```text
cargo::rustc-check-cfg=cfg(NAME)
cargo::rustc-check-cfg=cfg(NAME, values("a", "b"))
cargo::rustc-check-cfg=cfg(NAME, values(none(), "a"))
cargo::rustc-check-cfg=cfg(NAME, values(any()))
```

- `values(none())` allows the bare `cfg(NAME)` form alongside values.
- `values(any())` allows any value.
- Cargo enables `unexpected_cfgs` checking for the package when built with Cargo 1.80+.

## 5. Including generated files

```rust
// src/lib.rs
mod generated {
    include!(concat!(env!("OUT_DIR"), "/generated.rs"));
}
```

Keep generated modules private unless the generated API is intended to be public; public generated items are part of the crate's API and SemVer.
