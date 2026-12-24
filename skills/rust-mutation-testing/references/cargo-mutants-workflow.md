# `cargo-mutants` Workflow and Configuration

## Understanding Outcomes

| Outcome | Meaning | Action |
|---|---|---|
| `CAUGHT` | At least one test failed on the mutant | Good — tests detected the fault |
| `MISSED` | All tests passed despite the fault | Inspect: add a test, delete dead code, or skip if equivalent |
| `UNVIABLE` | Mutant did not compile | Ignore — normal for type-checked Rust code |
| `TIMEOUT` | Test suite exceeded timeout (often infinite loop) | Usually fine (counts as caught); check if baseline is too slow |

Results are written to `mutants.out/` (`missed.txt`, `caught.txt`, `timeout.txt`, `outcomes.json`). Add `mutants.out/` to `.gitignore`.

## Recommended `.cargo/mutants.toml`

Filter out noisy non-behavioral targets (logging, formatting, test helpers) once per repo:

```toml
# .cargo/mutants.toml
exclude_globs = [
    "src/bin/*",
    "benches/*",
    "tests/*",
]

exclude_re = [
    "impl (std::fmt::)?(Debug|Display) for",
    "tracing::(trace|debug|info|warn|error)!",
]

# Run only library unit tests if integration tests require external services
additional_cargo_test_args = ["--lib"]
```

## Fast PR-Scoped Mutation Testing

```bash
# Preview which functions in your diff will be mutated
git diff origin/main > /tmp/changes.diff
cargo mutants --list --in-diff /tmp/changes.diff

# Run with nextest for faster per-mutant feedback
cargo mutants --in-diff /tmp/changes.diff --test-tool=nextest -j 4
```
