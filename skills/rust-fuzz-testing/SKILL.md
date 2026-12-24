---
name: rust-fuzz-testing
description: Write and run coverage-guided, structure-aware fuzz targets in Rust with cargo-fuzz and arbitrary — uncover panics, out-of-bounds slices, integer overflows, OOMs, and hangs in parsers, decoders, and untrusted-input handlers, manage seed corpora, and convert every crash into a permanent unit test. Use when hardening code that processes untrusted bytes, network frames, file formats, or complex structured inputs.
---

# Rust Fuzz Testing

Use coverage-guided fuzzing (`cargo-fuzz` / libFuzzer) with `arbitrary` to feed millions of mutated inputs into parsers, decoders, and state machines until you uncover panics, arithmetic overflows, excessive allocations, or hangs.

## When to Use (and When Not To)

**Use when:**
- Code parses, decodes, decompresses, or validates untrusted input (`&[u8]`, `&str`, network packets, file formats, URLs, cryptographic envelopes).
- You want coverage-guided mutation over raw bytes or structured API sequences where hand-written unit tests and 256-case `proptest` runs miss deep branches.
- Hardening `unsafe` code boundaries (combine with ASan/MSan or run crash inputs under Miri).

**Do not use when:**
- Code performs real network/disk I/O or spawns external processes — fuzz pure in-memory parsing/logic entrypoints.
- A fast deterministic property test already covers the contract and you do not need coverage-guided byte mutation.
- You are on a platform where libFuzzer is unsupported (e.g., Windows without WSL/Linux CI) — run fuzzing in Linux CI or a container.

## Core Rules

1. **Keep fuzz targets fast, deterministic, and side-effect free.** Target >1,000 exec/s. No filesystem writes, no network sockets, no global mutable state leaking between iterations.
2. **Use `arbitrary::Arbitrary` for structured inputs.** Avoid hand-slicing `&[u8]` into multiple fields when `#[derive(Arbitrary)]` produces cleaner, better-mutated structured inputs.
3. **Never panic on expected `Err(_)` results.** In a fuzz target, `Err(_)` is a normal rejected input. Only panic when an invariant breaks (e.g., round-trip mismatch, unexpected internal panic).
4. **Bound allocations and work in the harness or parser.** Reject absurd declared lengths before calling `Vec::with_capacity(len)` on untrusted headers — otherwise libFuzzer will flag an OOM crash (which is a real DoS bug in your parser!).
5. **Turn every fuzz crash into a permanent `#[test]`.** Minimize the crashing artifact with `cargo fuzz tmin`, fix the root cause, and commit a regular unit test with the minimized input bytes so `cargo test` guards against regressions forever.
6. **Compile fuzz targets in CI even when you do not run long fuzzing sessions.** Run `cargo +nightly fuzz build` in CI so harnesses do not silently bitrot when library APIs change.

## Before / After

### Bad: unwraps untrusted parse errors and hand-slices raw bytes

```rust
#![no_main]
use libfuzzer_sys::fuzz_target;

fuzz_target!(|data: &[u8]| {
    // BAD: panics on every invalid input instead of testing real bugs
    let header = my_crate::parse_header(data).unwrap();
    let _ = my_crate::encode_header(&header);
});
```

### Good: structure-aware target checking no-panic + round-trip invariant

```rust
#![no_main]
use arbitrary::Arbitrary;
use libfuzzer_sys::fuzz_target;

#[derive(Arbitrary, Debug)]
struct FuzzInput<'a> {
    raw: &'a [u8],
    strict_mode: bool,
}

fuzz_target!(|input: FuzzInput<'_>| {
    if let Ok(parsed) = my_crate::parse_header(input.raw, input.strict_mode) {
        let reencoded = my_crate::encode_header(&parsed);
        let reparsed = my_crate::parse_header(&reencoded, input.strict_mode)
            .expect("re-encoded header must always parse");
        assert_eq!(parsed, reparsed);
    }
});
```

### Essential Commands

```bash
# Install once (requires nightly toolchain for -Z sanitizer / coverage flags)
cargo install cargo-fuzz

# Initialize fuzz/ workspace in your crate
cargo fuzz init

# Add a named target
cargo fuzz add parse_header

# Run with bounded time and memory (e.g., 60s smoke run, 2 GiB RSS limit)
cargo +nightly fuzz run parse_header -- -max_total_time=60 -rss_limit_mb=2048

# Minimize a crashing artifact before turning it into a unit test
cargo +nightly fuzz tmin parse_header fuzz/artifacts/parse_header/crash-<hash>

# Minimize corpus for fast future runs
cargo +nightly fuzz cmin parse_header
```

## Common Anti-Patterns

- **Calling `.unwrap()` on parser `Result`s in the harness.** That turns every invalid input into a false crash and stops libFuzzer immediately.
- **Swallowing real bugs with `catch_unwind`.** Let unexpected panics crash the fuzzer so they are captured as artifacts.
- **Ignoring OOMs or timeouts as "just fuzzer noise".** A 16-byte input that triggers a 4 GiB allocation or a 30-second regex/backtracking hang is a real denial-of-service vulnerability.
- **Leaving crash artifacts only in `fuzz/artifacts/` without a unit test.** Regular `cargo test` does not replay `fuzz/artifacts/`; always extract minimized inputs into `#[test]` regression cases.
- **Testing debug-only vs release overflow inconsistently.** `cargo-fuzz` enables debug assertions by default (`--dev` vs release optimization); keep overflow checks enabled so integer bugs surface.

## Stop Rules

- **Stop fuzzing and fix the harness** if exec/s drops below ~50 on a pure in-memory parser — you likely have an accidental I/O call, huge allocation, or quadratic loop.
- **Stop and add a seed corpus** if coverage plateaus after a few seconds on a structured format (e.g., magic headers or checksums) — random mutations rarely guess a 32-bit magic number or CRC without seeds.
- **Stop and report `Not run`** if nightly Rust or `cargo-fuzz` is not installed in the current environment; do not claim fuzzing passed without executing it.

## References

- [references/arbitrary-and-harnesses.md](references/arbitrary-and-harnesses.md) — Writing `Arbitrary` derives/impls, feature-gating `arbitrary`, and structuring differential and state-machine fuzz harnesses.
- [references/corpus-and-triage.md](references/corpus-and-triage.md) — Seed corpus setup, `tmin`/`cmin`, sanitizer flags, and turning crash artifacts into permanent unit tests.
