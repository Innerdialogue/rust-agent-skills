---
name: rust-build-rs-hygiene
description: "Use when writing, reviewing, or debugging a Cargo build.rs script — deciding whether a build script is needed at all, emitting cargo:: rerun-if-changed / rerun-if-env-changed directives (Rust 1.77+, or cargo: for older MSRV) without accidentally disabling default change tracking, writing only to OUT_DIR, keeping builds deterministic and offline (no network, timestamps, or host-dependent output), using links with cc/bindgen for native libraries, declaring custom cfg flags with cargo::rustc-check-cfg, and diagnosing rebuild loops or stale outputs."
---

# Rust build.rs Hygiene

## Overview

A build script runs before the crate is compiled and can emit instructions to Cargo: cfg flags, link libraries, environment variables, and rerun conditions. Because it runs on every developer's machine and in CI, a careless `build.rs` causes slow rebuilds, non-reproducible output, broken offline or vendored builds, and supply-chain risk.

This skill covers keeping build scripts minimal, explicit about their inputs, confined to `OUT_DIR`, and deterministic.

For feature flags as an alternative to build-time detection, see `rust-feature-flags-and-additive-features`. For compile-time cost, see `rust-compile-time-optimization`.

## When to Use (and When Not To)

**Use when:**

- Adding, changing, or reviewing a `build.rs`.
- Cargo rebuilds a crate on every build, or fails to rebuild after an input changed.
- A build fails offline, in vendored builds, or in sandboxed packaging.
- Integrating native code (`cc`), generating FFI bindings (`bindgen`), or embedding generated code via `include!`.
- Using custom `#[cfg(...)]` flags that trigger `unexpected_cfgs` warnings.

**When NOT to use:**

- Conditional compilation can be expressed with Cargo features or `cfg` on target (`target_os`, `target_arch`): prefer those.
- Embedding a static file: `include_str!` / `include_bytes!` track the file automatically.

## Core Rules

1. **Avoid `build.rs` unless needed.** Valid needs: compiling native code, generating bindings, generating code from inputs, probing the target environment, exposing `links` metadata.
2. **Declare every input explicitly** with `cargo::rerun-if-changed=<path>` and `cargo::rerun-if-env-changed=<VAR>`.
3. **Know the default-watch pitfall:** once a build script emits any `rerun-if-changed` (including for a missing path), Cargo stops watching the whole package by default. List all inputs, or keep the package watch intentionally.
4. **Write only inside `OUT_DIR`.** Never modify `src/`, `Cargo.toml`, or other tracked files; never write into the source tree.
5. **No network access.** Do not download sources, tools, or data during the build. Vendor inputs or generate them ahead of time.
6. **Be deterministic.** No timestamps, random values, absolute host paths, directory iteration order, or locale-dependent output in generated files.
7. **Use the `cargo::` instruction syntax on Rust 1.77+.** Use `cargo:` when the crate's MSRV is older; both are accepted by newer Cargo.
8. **Declare custom cfg names and values** with `cargo::rustc-check-cfg=` (Cargo 1.80+) so `unexpected_cfgs` does not warn and typos are caught.
9. **Use `links` only for native library ownership**; one package in the graph may link a given native library name.
10. **Keep build scripts fast**: cache-friendly, no redundant work, minimal build-dependencies.

## Workflow

### Phase 1: Decide whether a build script is needed

| Goal | Prefer |
|------|--------|
| Enable optional code paths | Cargo features + `#[cfg(feature = "...")]` |
| Platform-specific code | `#[cfg(target_os = "...")]`, `cfg(unix)`, etc. |
| Embed a file's contents | `include_str!` / `include_bytes!` |
| Compile C/C++ sources | `build.rs` + `cc` |
| Generate Rust FFI bindings from C headers | `build.rs` + `bindgen` |
| Generate Rust code from a schema or grammar | `build.rs` writing to `OUT_DIR`, or a pre-generated committed file |
| Detect compiler/target capabilities | `build.rs` with `rustc-cfg`, or `autocfg`-style checks |

### Phase 2: Declare inputs

**Before: implicit inputs and rebuild surprises**

```rust
// build.rs
use std::env;

fn main() {
    // Reads PROTO_DIR and schema/api.proto, but tells Cargo nothing.
    let dir = env::var("PROTO_DIR").unwrap_or_else(|_| "schema".into());
    generate(&format!("{dir}/api.proto"));
}

fn generate(_path: &str) {}
```

If any other `rerun-if-changed` is added later, changes to `schema/api.proto` or `PROTO_DIR` stop triggering rebuilds.

**After: explicit inputs**

```rust
// build.rs
use std::env;
use std::path::PathBuf;

fn main() {
    println!("cargo::rerun-if-changed=build.rs");
    println!("cargo::rerun-if-env-changed=PROTO_DIR");

    let dir = env::var("PROTO_DIR").unwrap_or_else(|_| "schema".into());
    let proto = PathBuf::from(&dir).join("api.proto");
    println!("cargo::rerun-if-changed={}", proto.display());

    let out_dir = PathBuf::from(env::var_os("OUT_DIR").expect("OUT_DIR set by Cargo"));
    generate(&proto, &out_dir.join("api.rs"));
}

fn generate(_input: &std::path::Path, _output: &std::path::Path) {}
```

Notes:

- If the script emits no rerun instructions, Cargo reruns it when any file in the package changes (respecting `include`/`exclude`).
- `rerun-if-changed` on a directory watches it recursively.
- Watching a path that does not exist makes Cargo rerun the script every time; only watch paths that exist or that you create deterministically.
- For MSRV < 1.77 use `cargo:rerun-if-changed=`.

### Phase 3: Write only to OUT_DIR

```rust
// build.rs
use std::env;
use std::fs;
use std::path::Path;

fn main() {
    println!("cargo::rerun-if-changed=data/table.csv");
    let out = Path::new(&env::var_os("OUT_DIR").unwrap()).join("table.rs");
    let csv = fs::read_to_string("data/table.csv").expect("read data/table.csv");

    let mut code = String::from("pub static TABLE: &[(&str, &str)] = &[\n");
    for line in csv.lines().filter(|l| !l.trim().is_empty()) {
        let (k, v) = line.split_once(',').expect("key,value");
        code.push_str(&format!("    ({k:?}, {v:?}),\n"));
    }
    code.push_str("];\n");

    // Only rewrite when content changed, to avoid needless recompiles downstream.
    if fs::read_to_string(&out).ok().as_deref() != Some(code.as_str()) {
        fs::write(&out, code).expect("write OUT_DIR/table.rs");
    }
}
```

```rust
// src/lib.rs
include!(concat!(env!("OUT_DIR"), "/table.rs"));
```

Writing into `src/` dirties version control, breaks read-only source checkouts (vendored/packaged builds), and races with parallel builds.

### Phase 4: Keep output deterministic

- Do not embed build time, git hashes that change without source changes, or random IDs unless explicitly required and declared as inputs.
- Sort directory listings before processing (`read_dir` order is unspecified).
- Use `{:?}` (debug formatting) or proper escaping when emitting string literals into generated Rust.
- Avoid depending on host tools whose versions change output; pin versions or vendor generators.
- Generated output should depend only on declared inputs and target configuration (`TARGET`, `HOST`, `OPT_LEVEL`, ...).

### Phase 5: Native libraries with links, cc, and bindgen

```toml
# Cargo.toml
[package]
links = "acme_native"

[build-dependencies]
cc = "1"
```

```rust
// build.rs
fn main() {
    println!("cargo::rerun-if-changed=native/acme.c");
    println!("cargo::rerun-if-changed=native/acme.h");

    cc::Build::new()
        .file("native/acme.c")
        .include("native")
        .compile("acme_native");
}
```

- `links` tells Cargo the package owns the native library `acme_native`; dependents can read metadata the build script emits with `cargo::metadata=KEY=VALUE` through `DEP_ACME_NATIVE_KEY` environment variables in their own build scripts.
- `cc` emits its own rerun directives for the sources it compiles; still declare headers and `build.rs` explicitly.
- `bindgen` generates Rust bindings from headers; it needs `libclang`. Commit generated bindings or document the requirement when consumers cannot rely on `libclang`. Gate bindgen behind a feature if regeneration is optional.
- Cross-compilation: respect `TARGET`/`HOST`; do not assume host libraries exist for the target.

### Phase 6: Custom cfg flags

```rust
// build.rs
fn main() {
    println!("cargo::rerun-if-changed=build.rs");
    println!("cargo::rustc-check-cfg=cfg(has_native_accel)");

    if std::env::var_os("CARGO_FEATURE_NATIVE").is_some() && target_supports_accel() {
        println!("cargo::rustc-cfg=has_native_accel");
    }
}

fn target_supports_accel() -> bool {
    matches!(std::env::var("CARGO_CFG_TARGET_ARCH").as_deref(), Ok("x86_64") | Ok("aarch64"))
}
```

```rust
// src/lib.rs
#[cfg(has_native_accel)]
pub fn accel() {}
```

For cfgs with values:

```rust
fn main() {
    println!("cargo::rustc-check-cfg=cfg(backend, values(\"fast\", \"portable\"))");
    println!("cargo::rustc-cfg=backend=\"portable\"");
}
```

Cargo 1.80 introduced passing `rustc-check-cfg` and enables the `unexpected_cfgs` lint for the crate. Without declarations, `#[cfg(has_native_accel)]` warns.

### Phase 7: Diagnose rebuilds and stale output

```sh
cargo build -v                 # shows "Dirty <pkg>: the file ... changed" / rerun reasons
cargo clean -p my-crate && cargo build -v
CARGO_LOG=cargo::core::compiler::fingerprint=info cargo build   # detailed fingerprint reasons
```

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| Rebuilds every time | Watched path missing; script writes into package dir; changing env var | Watch existing paths; write only to `OUT_DIR`; declare env inputs |
| Does not rebuild after input change | Some `rerun-if-changed` emitted, this input not listed | List all inputs |
| Fails in vendored/offline build | Network fetch or writes to source tree | Vendor inputs; write to `OUT_DIR` |
| Output differs between machines | Timestamps, paths, ordering | Remove non-determinism; sort inputs |
| `unexpected_cfgs` warning | Custom cfg not declared | `cargo::rustc-check-cfg` |

## Common Anti-patterns

| Anti-pattern | Why it hurts | Do instead |
|--------------|--------------|------------|
| `build.rs` to toggle features | Features already do this, better for unification | Cargo features |
| Emitting one `rerun-if-changed` and forgetting others | Stale builds | List every input |
| Watching a non-existent file | Rebuild every time | Watch existing paths only |
| Writing generated code to `src/` | Dirty tree, read-only checkouts fail | `OUT_DIR` + `include!` |
| Downloading files during build | Breaks offline/vendored builds; supply-chain risk | Vendor or pre-generate |
| Embedding timestamps | Non-reproducible builds | Omit or take from a declared input |
| Running `git` to get a hash without watching `.git` state | Stale or surprising values | Declare inputs or avoid |
| Custom cfg without `rustc-check-cfg` | `unexpected_cfgs` warnings; typos unnoticed | Declare cfgs |
| Heavy build-dependencies | Slow clean builds | Minimise; pre-generate |

## Stop Rules

Stop and report (or ask) when:

- The build script's purpose can be met by features, target `cfg`, or `include_str!`: propose removing it instead of extending it.
- The crate's MSRV is unknown and affects `cargo::` vs `cargo:` syntax or `rustc-check-cfg` availability.
- A build script needs network access, secrets, or writes outside `OUT_DIR`: do not add that; report the design problem.
- Native library or `links` ownership conflicts with another package in the dependency graph.
- Rebuild diagnosis requires tools or environment not available: report what was `Not run`.

## References

- [`references/build-script-directives.md`](references/build-script-directives.md) — instruction reference (`cargo::` vs `cargo:`), rerun semantics, environment variables Cargo sets, cfg declaration syntax.
- [`references/build-script-review-checklist.md`](references/build-script-review-checklist.md) — review checklist, determinism rules, native build notes, troubleshooting table.
