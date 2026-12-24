---
name: rust-zero-dependency-design
description: Decide when std, core, or alloc beats adding a third-party crate, and keep Rust dependency trees small — replace micro-crates with std APIs (OnceLock/LazyLock, std::io::IsTerminal, std::thread::scope, std::error::Error, std::env, std::fs, std::time), inspect the graph with cargo tree -d and cargo tree -e normal, avoid proc-macro cost on default builds, isolate optional dependencies such as serde, tracing, and tokio behind opt-in Cargo features, and recognise when not to roll your own (cryptography, TLS, complex parsers, Unicode segmentation, regex).
---

# Rust Zero-Dependency Design

## Overview

Every dependency adds compile time, binary size, a possible MSRV floor, audit surface, license obligations, and SemVer churn. Many small crates exist only because the std API they wrap did not exist yet. Prefer `std`/`core`/`alloc` when it does the job well; keep genuinely useful integrations optional; and never hand-roll security-sensitive or specification-heavy code just to avoid a dependency.

Zero dependencies is a means, not a goal. The goal is the smallest dependency set that is correct, maintained, and appropriate for the crate's users.

## When to Use (and When Not To)

Use this skill when:

- Adding a dependency and deciding whether std already covers the need.
- Auditing a crate or workspace for redundant micro-dependencies (`once_cell`, `lazy_static`, `atty`, `is-terminal`, older scoped-thread helpers).
- Compile times or binary size are dominated by dependencies or proc macros.
- `cargo tree -d` shows duplicate versions pulled by small helpers.
- Designing features so `serde`, `tracing`, `tokio`, or similar integrations are opt-in.
- Writing a library that wants to be `no_std`-friendly or embeddable.

Do **not** use this skill for:

- Upgrading existing dependencies (`rust-dependency-upgrade`).
- Detailed feature-flag mechanics and additivity (`rust-feature-flags-and-additive-features`).
- Runtime performance tuning unrelated to dependencies (`rust-performance-optimization`).

## Core Rules

1. **Check std first.** Before adding a crate, look for a stable std/core/alloc API that covers the need on the project's MSRV.
2. **Respect the MSRV.** A std replacement is only valid if it was stabilised at or before the crate's `rust-version`.
3. **Count transitive cost, not just direct dependencies.** One direct dependency can pull dozens.
4. **Optional means off by default.** Integrations like serialization, logging facades, or async runtimes go behind opt-in features unless they are the crate's core purpose.
5. **Do not roll your own** cryptography, TLS, random number generation for security, Unicode segmentation/normalisation, regular expressions, or complex format parsers (unless the format is trivial and fully specified for your limited use).
6. **Small std-based code must be correct and tested.** Replacing a crate with hand-written code trades dependency risk for maintenance risk.
7. **Measure.** Compare `cargo tree`, build times, and artifact size before and after.

## Workflow

### Step 1: Inventory the dependency graph

```sh
cargo tree -e normal                 # normal (non-dev, non-build) dependencies
cargo tree -e normal,build           # include build-dependencies (proc macros live here)
cargo tree -d                        # duplicated versions
cargo tree -i <crate>                # who pulls in <crate>
```

For each direct dependency record: purpose, whether std can replace it on the MSRV, transitive count, proc macros involved, whether it appears in the public API, and whether it is optional today.

### Step 2: Replace micro-crates with std where the MSRV allows

| Need | Older crate | std replacement | Stable since |
|------|-------------|-----------------|--------------|
| One-time init cell | `once_cell::sync::OnceCell` | `std::sync::OnceLock` | 1.70 |
| Lazy global | `lazy_static`, `once_cell::sync::Lazy` | `std::sync::LazyLock` | 1.80 |
| Lazy thread-local | `thread_local!` + `RefCell` / `once_cell` | `std::thread::LocalKey` with `const { ... }` init (1.59) | 1.59 |
| TTY detection | `atty`, `is-terminal` | `std::io::IsTerminal` | 1.70 |
| Scoped threads | older scoped-thread crates | `std::thread::scope` | 1.63 |
| Available parallelism | `num_cpus` | `std::thread::available_parallelism` | 1.59 |
| Instant / duration | older time helpers | `std::time::{Instant, Duration, SystemTime}` | long stable |
| Error trait and source chaining | small error crates for simple cases | `std::error::Error` + `Display` | long stable |
| Environment, args | small env helpers | `std::env` | long stable |
| File IO, temp paths | small fs helpers for simple cases | `std::fs`, `std::env::temp_dir` | long stable |
| Type-erased errors | `anyhow` for library internals | `Box<dyn Error + Send + Sync>` | long stable |
| Integer `checked_*`/`saturating_*`, `div_ceil` | small math helpers | inherent integer methods (`div_ceil` 1.73) | varies |

Before (extra dependency for a lazy global):

```rust
use once_cell::sync::Lazy;

static GREETING: Lazy<String> = Lazy::new(|| String::from("hello"));
```

After (MSRV >= 1.80):

```rust
use std::sync::LazyLock;

static GREETING: LazyLock<String> = LazyLock::new(|| String::from("hello"));
```

After (MSRV 1.70 to 1.79, using `OnceLock`):

```rust
use std::sync::OnceLock;

static GREETING: OnceLock<String> = OnceLock::new();

fn greeting() -> &'static str {
    GREETING.get_or_init(|| String::from("hello"))
}
```

Before (TTY detection crate):

```rust
if atty::is(atty::Stream::Stdout) {
    println!("colour");
}
```

After:

```rust
use std::io::IsTerminal;

if std::io::stdout().is_terminal() {
    println!("colour");
}
```

More replacements: [std replacements for common micro-crates](references/stdlib-replacements.md).

### Step 3: Write small std-based alternatives carefully

Simple error types without a derive crate:

```rust
use std::fmt;

#[derive(Debug)]
pub enum ConfigError {
    MissingKey(String),
    Io(std::io::Error),
}

impl fmt::Display for ConfigError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ConfigError::MissingKey(k) => write!(f, "missing key `{k}`"),
            ConfigError::Io(e) => write!(f, "I/O error: {e}"),
        }
    }
}

impl std::error::Error for ConfigError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            ConfigError::Io(e) => Some(e),
            ConfigError::MissingKey(_) => None,
        }
    }
}

impl From<std::io::Error> for ConfigError {
    fn from(e: std::io::Error) -> Self {
        ConfigError::Io(e)
    }
}
```

A derive-based error crate is reasonable when there are many variants; the point is to decide, not to forbid.

### Step 4: Make integrations optional

Before (serialization forced on every user):

```toml
[dependencies]
serde = { version = "1", features = ["derive"] }
```

After:

```toml
[dependencies]
serde = { version = "1", features = ["derive"], optional = true }

[features]
serde = ["dep:serde"]
```

```rust
#[derive(Debug, Clone)]
#[cfg_attr(feature = "serde", derive(serde::Serialize, serde::Deserialize))]
pub struct Config {
    pub name: String,
}
```

- Use `dep:` so the optional dependency does not create an implicit feature of the same name unless you want one.
- Gate `tracing` instrumentation similarly, or use lightweight `log` only if needed.
- Do not make a runtime (`tokio`, async executors) a default dependency of a runtime-agnostic library.
- Verify both sides: `cargo check --no-default-features` and `cargo check --all-features`.

### Step 5: Watch proc macros and build dependencies

- Proc-macro crates compile for the host and pull in parser crates (`syn`, `quote`, `proc-macro2`). Several derive-heavy dependencies multiply that cost.
- Prefer derives only where they earn their keep; hand-written impls are fine for a few types.
- Inspect with `cargo tree -e build`.

### Step 6: Know when not to roll your own

| Domain | Why a dependency is justified |
|--------|-------------------------------|
| Cryptography, password hashing, TLS | Correctness and side-channel safety need vetted implementations |
| Secure randomness | OS entropy handling is subtle |
| Regular expressions | Unicode, performance, and ReDoS-safety are hard |
| Unicode segmentation, normalisation, case mapping | Large tables and spec rules |
| Complex parsers (JSON, TOML, YAML, full URLs, dates/time zones) | Spec edge cases; use well-tested crates or keep your accepted subset tiny and tested |
| Compression, image/audio codecs | Format complexity and safety |

If avoiding a dependency in these areas is mandatory (for example constrained embedded targets), treat it as a design decision requiring review, tests against reference vectors, and explicit user approval.

### Step 7: Verify and report

```sh
cargo tree -e normal
cargo tree -d
cargo check --all-targets
cargo check --no-default-features
cargo check --all-features
cargo test --all-features
cargo +<msrv> check --all-targets     # replacement must respect MSRV; Not run if toolchain missing
```

Optional measurements: `cargo build --timings` (compile time), artifact sizes under `target/release`. Report before/after dependency counts, duplicates, and each gate as `Passed` / `Failed` / `Not run`.

Decision matrix: [Dependency decision matrix](references/dependency-decision-matrix.md).

## Common Anti-Patterns

| Anti-pattern | Why it hurts | Do instead |
|--------------|--------------|------------|
| Adding `lazy_static`/`once_cell` on MSRV >= 1.70/1.80 | Unnecessary dependency | `OnceLock` / `LazyLock` |
| Replacing a crate with a std API newer than the MSRV | Breaks MSRV builds | Check stabilisation version first |
| `serde`/derive dependencies enabled by default in a core library | Forces cost on all users | Optional feature, off by default |
| Hand-written crypto, regex, or Unicode handling to stay dependency-free | Security and correctness risk | Use vetted crates |
| Counting only direct dependencies | Hidden transitive bloat | `cargo tree -e normal,build` |
| Many small helper crates each pulling different versions | Duplicates, longer builds | `cargo tree -d`; consolidate or replace |
| Exposing dependency types in public API while claiming independence | Users inherit the dependency's SemVer | Keep dependency types internal |
| Removing a dependency without tests for the replacement | Behaviour drift | Add characterization tests first |

## Stop Rules

Stop and ask the user when:

- Removing a dependency would change public API (a dependency type is exposed) or feature names.
- The replacement requires raising the MSRV.
- The only way to drop a dependency is to hand-roll security-sensitive or spec-heavy functionality.
- A dependency is mandated by the project's platform, policy, or interoperability needs.
- Measurements are unavailable and the justification rests only on performance claims; report what was and was not measured.

## References

- [std replacements for common micro-crates](references/stdlib-replacements.md)
- [Dependency decision matrix](references/dependency-decision-matrix.md)
