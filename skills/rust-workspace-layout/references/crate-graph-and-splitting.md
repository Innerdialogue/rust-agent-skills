# Crate Graph and Bin/Lib Splitting Reference

Companion to [`../SKILL.md`](../SKILL.md). Patterns for shaping dependencies between workspace members.

## 1. Layering rules

1. **Lower layers never depend on higher layers.** Types and core know nothing about adapters, CLIs, or servers.
2. **Stable crates sit low.** Frequently changing crates (CLI flags, HTTP routes) sit high so their churn does not rebuild the core.
3. **Adapters depend on core, not on each other.** If two adapters need shared code, push it down into core or a small shared crate.
4. **Binaries sit at the top** and wire everything together. Nothing depends on a binary crate.
5. **No cycles**, including through dev-dependencies of published crates that become normal dependencies elsewhere (dev-dependency cycles within a workspace are allowed by Cargo but usually signal a layout smell).

Inspect edges:

```sh
cargo tree --workspace -e normal --depth 1
cargo metadata --no-deps --format-version 1   # "dependencies" per package
```

## 2. Cycle-breaking decision matrix

| Symptom | Likely cause | Preferred fix |
|---------|--------------|---------------|
| `cyclic package dependency: package A depends on B ... B depends on A` and both use the same data types | Shared types live in one of the two crates | Extract the shared types/errors into a `*-types` crate both depend on |
| Core calls into an adapter (storage, network, clock) and the adapter uses core types | Core depends on a concrete implementation | Define a trait in core; implement it in the adapter; inject at the binary |
| Test helpers in crate X need crate Y, and Y needs X | Test utilities mixed with production code | Move test utilities to a `*-test-support` crate that depends on both, used only as a dev-dependency |
| Two feature areas call each other | Responsibilities split along the wrong line | Merge the two crates, or move the shared behaviour to a lower crate |

### Extract shared types

```text
Before:
  acme-core  -> acme-proto
  acme-proto -> acme-core

After:
  acme-core  -> acme-types
  acme-proto -> acme-types
```

Keep `acme-types` dependency-light (ideally std-only) so every layer can afford it.

### Invert with a trait

```rust
// acme-core: owns the port
pub trait Clock {
    fn now_unix_secs(&self) -> u64;
}

pub fn is_expired<C: Clock>(clock: &C, deadline: u64) -> bool {
    clock.now_unix_secs() > deadline
}
```

```rust
// acme-adapters: implements the port
pub struct SystemClock;

impl acme_core::Clock for SystemClock {
    fn now_unix_secs(&self) -> u64 {
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0)
    }
}
```

```rust
// test double in core's own tests
struct FixedClock(u64);
impl acme_core::Clock for FixedClock {
    fn now_unix_secs(&self) -> u64 {
        self.0
    }
}
```

Use generics (`<C: Clock>`) for zero-cost static dispatch, or `&dyn Clock` / `Box<dyn Clock>` when the implementation is chosen at runtime or generic spread is a compile-time problem.

## 3. Bin/lib split checklist

- [ ] Argument parsing, environment reading, and process exit live in `main.rs`.
- [ ] Business logic, validation, and I/O orchestration live in the library and return `Result`.
- [ ] Library functions accept paths/readers as parameters instead of reading global state, so tests can pass fixtures.
- [ ] Errors are typed in the library; `main` formats them for humans and picks exit codes.
- [ ] Integration tests in `tests/` exercise the library API; CLI-level tests (if any) only check argument handling and exit codes.
- [ ] Multiple executables: `src/bin/*.rs` for small ones sharing dependencies; separate binary crates when they need different dependencies or features.

Layout options:

```text
# single package
acme/
├── Cargo.toml
└── src/
    ├── lib.rs
    ├── main.rs
    └── bin/inspect.rs

# workspace
acme/
├── Cargo.toml            # [workspace]
└── crates/
    ├── acme-core/        # lib
    ├── acme-cli/         # bin (depends on acme-core)
    └── acme-server/      # bin (depends on acme-core)
```

## 4. Compile-time and target hygiene

| Practice | Reason |
|----------|--------|
| Shared root `target/` | Members reuse compiled dependencies |
| Profiles only at workspace root | Member `[profile]` tables are ignored |
| Optional heavy deps behind features | Default builds stay small |
| Avoid `build.rs` in low-level crates unless necessary | Rebuilds propagate upward |
| Keep proc-macro crates small | Proc macros are compiled for the host and run on every dependent build |
| `cargo build --timings` | Finds crates that dominate build time |
| `cargo tree --workspace -d` | Finds duplicate dependency versions that inflate build time and binary size |
| Git-ignore `target/` | Build output is reproducible and large |

## 5. Publishing internal crates

- Internal-only crates: set `publish = false`.
- Internal crates that are published: give them a clear stability note; path dependencies on them from other published members need a `version`.
- Before publishing, check order: dependencies first (`acme-types`, then `acme-core`, then adapters), and run `cargo publish -p <member> --dry-run` per member when network access is available (report `Not run` otherwise).
