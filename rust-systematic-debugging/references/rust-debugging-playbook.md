# Rust debugging playbook

Concrete commands for the workflow in [../SKILL.md](../SKILL.md). Run the narrowest command first. Ask before broad, expensive, or checkout-changing commands. Replace `<name>` with the test name.

## Reproduce
| Goal | Command |
| --- | --- |
| One unit/integration test | `cargo test <name>` |
| Exactly one test (avoid prefix matches) | `cargo test <name> -- --exact` |
| One integration test file | `cargo test --test <file_stem> <name>` |
| Show stdout/stderr of passing tests too | `cargo test <name> -- --nocapture` |
| Doctests only | `cargo test --doc <name>` |
| A repro binary | `cargo run --example <name>` or `cargo run --bin <name> -- <args>` |
| Bound a hanging run (Unix) | `timeout 30 cargo test <name>` |

A valid reproduction fails for the **reported** reason. Record the exact failure text.

## Backtraces and output
- `RUST_BACKTRACE=1 cargo test <name> -- --nocapture`: backtrace without std/runtime frames.
- `RUST_BACKTRACE=full cargo test <name>`: every frame, including std and test harness.
- Panic lines look like `thread '<test>' panicked at src/lib.rs:12:5:` followed by the message (for example `attempt to subtract with overflow`, `index out of bounds: the len is 2 but the index is 5`, `called \`Option::unwrap()\` on a \`None\` value`).
- PowerShell: `$env:RUST_BACKTRACE=1; cargo test <name>`.
- `dbg!(expr)` prints file, line and value to stderr; remove before finishing.

## Configuration isolation
- Release vs debug: `cargo test <name> --release`. Debug builds check integer overflow and run `debug_assert!`; release builds wrap overflowing integer arithmetic by default. A bug that appears in only one profile points at overflow or debug assertions.
- Features: `cargo test <name> --no-default-features`, `cargo test <name> --features <f>`.
- Target: `cargo test <name> --target <triple>` (needs the target installed; ask first).
- Toolchain: `rustc --version`, `rustup show active-toolchain` (if rustup is used), `rust-toolchain.toml`.

## Bisecting
- Project regression (changes the working tree; ask first, and make sure the tree is clean):
  ```
  git bisect start
  git bisect bad                 # current commit fails
  git bisect good <known-good>
  git bisect run cargo test <name>
  git bisect reset               # always, when done
  ```
  `git bisect run` treats exit code 0 as good, 1–127 (except 125) as bad, and 125 as "skip". A commit that does not compile exits non-zero, so it may be misclassified; check compile failures manually.
- Toolchain regression (`cargo-bisect-rustc`, downloads many nightly toolchains; ask first):
  `cargo bisect-rustc --start <YYYY-MM-DD> --end <YYYY-MM-DD> -- test <name>`

## Flaky tests
- Alone: `cargo test <name> -- --exact`. Serial: `cargo test -- --test-threads=1`. With output: `cargo test <name> -- --nocapture`.
- Repeat to measure (agree first; can be slow): `for i in $(seq 1 50); do cargo test <name> -q || { echo "failed on run $i"; break; }; done`.
- With `cargo-nextest` (optional): `cargo nextest run <name>` runs each test in its own process, which separates in-process shared-state flakiness from external causes.
- Common causes: `static`/global state or environment variables shared by parallel tests, fixed temp file names or ports, assumed `HashMap` order, wall-clock timing, tests that depend on execution order.
- Fixes: per-test state, unique temp paths, injected clocks, sorted comparison. Not sleeps, retries, or `#[ignore]`.

## Async hangs, deadlocks, starvation
- Always bound the run: `timeout 30 cargo test <name> -- --nocapture`.
- Patterns to look for:
  - blocking inside async: `std::thread::sleep`, blocking file/network I/O, long CPU loops, or `std::sync::Mutex` waits on a runtime with few worker threads;
  - a guard held across `.await` (`let g = mutex.lock()...; other().await;`), especially with a current-thread runtime or `std::sync::Mutex`;
  - waiting on a bounded channel that nobody drains, or two tasks each waiting for the other;
  - `tokio::select!` loops where one branch is always ready and starves the others.
- Tokio test runtimes: `#[tokio::test]` uses the current-thread runtime by default; `#[tokio::test(flavor = "multi_thread")]` can expose or hide different deadlocks.
- Optional tooling: `tokio-console` (needs `console-subscriber` and `RUSTFLAGS="--cfg tokio_unstable"`) shows task states and waits. Otherwise log before/after each `.await`.

## Unsafe / undefined behaviour
- Miri (nightly; ask before installing): `rustup +nightly component add miri`, then `cargo +nightly miri test <name>`. Miri reports UB on the paths it executes only; it does not support all FFI or syscalls.
- Sanitizers (nightly, mainly Linux x86_64; ask first): `RUSTFLAGS="-Zsanitizer=address" cargo +nightly test <name> --target x86_64-unknown-linux-gnu`; `thread` for data races. Usually needs `build-std` or matching std support.
- Native debuggers (`gdb`, `lldb`, `rust-gdb`) help with crashes and segfaults when available.

## Verification gate checklist
1. Regression test failed before the fix, for the reported reason.
2. Regression test passes after the fix.
3. Relevant `cargo test` suite passes.
4. Debug output removed; no new warnings.
5. Every check listed with its exact command and `Passed` / `Failed` / `Not run`.
