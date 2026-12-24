# Custom Strategies, Shrinking, and Regression Seeds

## Composing Strategies with `prop_compose!`

Use `prop_compose!` to build domain types without boilerplate `Strategy` impls:

```rust
use proptest::prelude::*;

#[derive(Debug, Clone, PartialEq, Eq)]
struct DateRange {
    start: u32,
    end: u32,
}

prop_compose! {
    fn arb_date_range()(start in 0u32..10_000, len in 0u32..365) -> DateRange {
        DateRange {
            start,
            end: start + len,
        }
    }
}
```

Why this beats `prop_filter`: `(start, len)` is 100% valid by construction and shrinks `start` and `len` independently toward `0`.

## Recursive Structures with `prop_recursive`

Always bound depth, total node count, and branching factor:

```rust
use proptest::prelude::*;

#[derive(Debug, Clone)]
enum Expr {
    Lit(i32),
    Neg(Box<Expr>),
    Add(Box<Expr>, Box<Expr>),
}

fn arb_expr() -> impl Strategy<Value = Expr> {
    let leaf = any::<i32>().prop_map(Expr::Lit);
    leaf.prop_recursive(
        4,   // max depth
        64,  // desired total nodes
        4,   // items per collection
        |inner| {
            prop_oneof![
                inner.clone().prop_map(|e| Expr::Neg(Box::new(e))),
                (inner.clone(), inner).prop_map(|(a, b)| Expr::Add(Box::new(a), Box::new(b))),
            ]
        },
    )
}
```

## Shrinking Tips

- **Prefer `prop_map` over `prop_flat_map`** whenever the second input does not strictly depend on the first. Flat-maps must re-run inner strategies during shrinking.
- **Keep enum weights realistic** with `prop_oneof![3 => ..., 1 => ...]` when rare error variants would otherwise dominate or starve normal paths.
- **Avoid opaque types in failure output:** derive `Debug` on all generated types so shrunk counterexamples are readable.

## Regression Seed Files (`proptest-regressions/`)

When a `proptest!` test fails, `proptest` writes a seed line to `proptest-regressions/<module_path>.txt`.

1. Keep `proptest-regressions/` tracked in git (do **not** add it to `.gitignore`).
2. Fix the bug, re-run `cargo test` to confirm the persisted seed now passes, and leave the seed file committed as a permanent regression test.
3. For tests in integration files under `tests/`, `proptest` defaults to `FileFailurePersistence::SourceParallel("proptest-regressions")`. Override per-test only if needed via `ProptestConfig`:

```rust
proptest! {
    #![proptest_config(ProptestConfig {
        cases: 512,
        .. ProptestConfig::default()
    })]

    #[test]
    fn custom_case_count(x in 0u64..10_000) {
        prop_assert!(x < 10_000);
    }
}
```
