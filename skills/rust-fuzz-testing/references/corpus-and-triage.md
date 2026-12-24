# Corpus Management and Crash Triage

## Seeding the Corpus

Place valid, diverse sample files (small, valid, near-limit, malformed-but-valid-header) in `fuzz/corpus/<target>/`:

```bash
mkdir -p fuzz/corpus/parse_header
cp tests/fixtures/*.bin fuzz/corpus/parse_header/
cargo +nightly fuzz run parse_header -- -max_total_time=120
```

Seed inputs let libFuzzer bypass magic-byte checks immediately and spend mutations on deep parser states.

## Minimizing Artifacts and Corpora

| Goal | Command |
|---|---|
| Shrink one crash file to smallest failing input | `cargo +nightly fuzz tmin <target> <crash_file>` |
| Deduplicate corpus while keeping coverage | `cargo +nightly fuzz cmin <target>` |
| Replay a single crash without fuzzing | `cargo +nightly fuzz run <target> <crash_file>` |
| Run with AddressSanitizer (default on Linux) | `cargo +nightly fuzz run --sanitizer=address <target>` |
| Run without sanitizer for max speed | `cargo +nightly fuzz run --sanitizer=none <target>` |
| Bound input length to avoid huge allocations | `cargo +nightly fuzz run <target> -- -max_len=4096` |

## Converting a Crash into a Permanent Unit Test

1. Minimize the crash:
   ```bash
   cargo +nightly fuzz tmin parse_header fuzz/artifacts/parse_header/crash-abc123
   ```
2. Inspect the minimized bytes (`xxd` or `od -tx1`).
3. Add a unit test in the crate (no `cargo-fuzz` dependency needed):

```rust
#[test]
fn regression_fuzz_crash_truncated_length_prefix() {
    // Minimized from fuzz/artifacts/parse_header/crash-abc123
    let input: &[u8] = &[0x00, 0x01, 0xff, 0xff];
    let _ = parse_header(input, false); // must not panic or OOM
}
```

4. Fix the bug, verify `cargo test` passes, and delete the temporary local artifact if you do not track `fuzz/artifacts/` in git.
