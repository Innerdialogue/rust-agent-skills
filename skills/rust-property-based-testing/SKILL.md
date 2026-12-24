---
name: rust-property-based-testing
description: Write invariant-based property tests in Rust with proptest — express round-trip, idempotence, oracle, and algebraic invariants, build custom Strategy generators that avoid rejection loops, shrink failures to minimal counterexamples, and commit proptest-regressions/ seed files. Use when unit tests only sample a few hand-picked inputs for parsers, serializers, state machines, math, or domain invariants.
---

# Rust Property-Based Testing

Test invariants across thousands of generated inputs instead of asserting a handful of hand-picked examples. Use `proptest` to find edge cases (empty inputs, integer overflow, Unicode boundaries, weird state sequences) and automatically shrink failures to the smallest counterexample.

## When to Use (and When Not To)

**Use when:**
- Code has clear invariants: encode/decode round-trips, normalization idempotence, sorting/ordering laws, parser total-safety (no panics on arbitrary bytes), or equivalence against a simple reference implementation (oracle).
- Input spaces are combinatorially large (strings, ASTs, trees, graphs, byte streams, API call sequences).
- Bug fixes reveal an entire class of edge cases rather than one isolated typo.

**Do not use when:**
- The property would merely re-implement the production logic line-for-line (tautological test).
- The code under test relies on slow external I/O, network calls, or non-deterministic wall clocks — test pure core logic with `proptest` and keep I/O in thin integration tests.
- The domain is tiny and finite (e.g., 4 enum variants) — exhaustively iterate all cases in a regular `#[test]` instead.

## Core Rules

1. **State a real invariant, never mirror the implementation.** Pick from round-trip, idempotence, oracle comparison, conservation/monotonicity, or no-panic totality. See [references/property-patterns.md](references/property-patterns.md).
2. **Generate valid domain inputs directly; avoid heavy `prop_filter`.** Construct structured inputs via combinators (`prop_map`, `prop_flat_map`, `prop_compose!`) instead of generating arbitrary values and rejecting 95% of them.
3. **Shrink towards simplicity.** Keep strategies composable so `proptest` can shrink counterexamples cleanly. Avoid `prop_flat_map` when independent tuples + `prop_map` suffice, because flat-map chains shrink more slowly.
4. **Commit `proptest-regressions/` seed files.** Whenever `proptest` finds a failure, it writes the failing seed under `proptest-regressions/`. Check that file into version control so the counterexample replays first on every future `cargo test`.
5. **Bound input sizes.** Constrain collection lengths and recursive depth (`prop::collection::vec(..., 0..64)`) so default test runs finish in milliseconds and never OOM.
6. **Keep assertions diagnostic.** Use `prop_assert!`, `prop_assert_eq!`, and `prop_assert_ne!` instead of `assert!` so `proptest` shrinks without spamming panic backtraces on every intermediate shrink step.

## Before / After

### Bad: tautological property + heavy filtering + noisy `assert_eq!`

```rust
use proptest::prelude::*;

proptest! {
    #[test]
    fn bad_slug_test(s in ".*") {
        // Rejects most random strings -> slow or hits max local rejects
        prop_assume!(!s.is_empty() && s.is_ascii());
        let slug = to_slug(&s);
        // Re-implements the function under test!
        assert_eq!(slug, s.to_ascii_lowercase().replace(' ', "-"));
    }
}
```

### Good: direct strategy + idempotence & character-set invariants

```rust
use proptest::prelude::*;

fn raw_title() -> impl Strategy<Value = String> {
    "[A-Za-z0-9 _-]{1,64}"
}

proptest! {
    #[test]
    fn slug_is_idempotent_and_url_safe(title in raw_title()) {
        let once = to_slug(&title);
        let twice = to_slug(&once);

        prop_assert_eq!(&once, &twice);
        prop_assert!(
            once.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-'),
            "unexpected byte in slug: {once:?}"
        );
        prop_assert!(!once.starts_with('-') && !once.ends_with('-'));
    }
}
```

### Cargo Setup

```toml
[dev-dependencies]
proptest = "1"
```

Run with deterministic case counts or higher iteration budgets in CI:

```bash
# Default (256 cases per test)
cargo test

# Deeper sweep before release or on tricky parsers
PROPTEST_CASES=5000 cargo test --test property_tests
```

## Common Anti-Patterns

- **Re-implementing the algorithm inside the test.** If you write the same formula on both sides of `prop_assert_eq!`, bugs in your mental model pass both.
- **Overusing `prop_assume!` / `prop_filter`.** High rejection rates trigger `TooManyRejects` failures and mask untested input regions.
- **Ignoring `proptest-regressions/` in `.gitignore`.** Ignoring regression files discards shrunk counterexamples and turns fixed bugs into intermittent CI failures.
- **Using `assert_eq!` inside `proptest!`.** Every shrinking step prints a full panic hook unless you use `prop_assert_eq!`.
- **Unbounded recursive strategies.** Generating arbitrary ASTs or JSON trees without `prop_recursive(depth, desired_size, items_per_collection, ...)` causes stack overflows or multi-second shrinks.
- **Unseeded randomness inside the test body.** Calling `rand::thread_rng()` inside a `proptest!` block breaks shrinking and makes regression seeds non-reproducible; thread all randomness through `Strategy`.

## Stop Rules

- **Stop and switch to an exhaustive unit test** if the input domain has fewer than ~1,000 discrete values — exhaustive enumeration is faster and 100% complete.
- **Stop and switch to `cargo-fuzz`** if you need coverage-guided exploration of raw byte parsers for panics, OOMs, or hangs over millions of iterations.
- **Stop and investigate the strategy** if `proptest` fails with `TestError::Abort("Too many global rejects")` — fix the generator instead of raising `max_global_rejects`.

## References

- [references/property-patterns.md](references/property-patterns.md) — High-signal invariant patterns (round-trip, idempotence, oracle, algebraic laws, state-machine models) with Rust templates.
- [references/strategies-and-shrinking.md](references/strategies-and-shrinking.md) — Custom `Strategy` design with `prop_compose!`, `prop_recursive`, shrinking behavior, and `proptest-regressions/` workflow.
