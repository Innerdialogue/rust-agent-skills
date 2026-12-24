# Macro Debugging and Testing

Companion to [`../SKILL.md`](../SKILL.md).

## 1. Viewing expansions

| Goal | Command | Toolchain |
|------|---------|-----------|
| Expand a crate or module | `cargo expand` / `cargo expand module::path` | Stable + `cargo-expand` |
| Expand a specific test | `cargo expand --test integration_test` | Stable + `cargo-expand` |
| Expand without extra tools | `cargo +nightly rustc --profile=check -- -Zunpretty=expanded` | Nightly |
| Keep macro names unexpanded one level | `rustc -Zunpretty=expanded,hygiene` | Nightly |

Read expansions for: unexpected paths, duplicated evaluation of `$x:expr` (evaluate once into a `let` binding), missing parentheses around expressions, and leaked helper names.

## 2. Common expansion errors

| Error (typical wording) | Likely cause | Fix |
|-------------------------|--------------|-----|
| `cannot find macro X in this scope` | Helper macro not exported, or called without `$crate::` downstream | `#[macro_export]` the helper; call `$crate::X!` |
| `use of undeclared crate or module` | `crate::` inside exported macro | `$crate::` |
| `failed to resolve: use of undeclared type` for `std` items | Caller shadows `std` or missing import | Absolute `::std::` / `::core::` |
| `no rules expected the token ...` | Input does not match any rule; often trailing comma or wrong separator | Add `$(,)?`; check separators |
| `X is not allowed after expr fragments` | Follow-set violation | Restructure matcher or capture `tt` |
| `recursion limit reached while expanding` | TT muncher over long input | Use repetition, or raise `recursion_limit` as last resort |
| `expected expression, found ...` inside expansion | Missing parentheses around `$e:expr` in operator context | Wrap: `($e)` |
| `local ambiguity` / `meta-variable repeats` | Mismatched repetition nesting | Align repetition depth and operators |

## 3. Parenthesise captured expressions

```rust
macro_rules! doubled_bad {
    ($e:expr) => { $e * 2 }; // doubled_bad!(1 + 2) expands to 1 + 2 * 2 = 5
}

macro_rules! doubled_good {
    ($e:expr) => { ($e) * 2 }; // 6
}

fn main() {
    assert_eq!(doubled_bad!(1 + 2), 5);
    assert_eq!(doubled_good!(1 + 2), 6);
}
```

Also evaluate captured expressions once:

```rust
macro_rules! square {
    ($e:expr) => {{
        let value = $e; // evaluated once even if $e has side effects
        value * value
    }};
}

fn main() {
    let mut n = 2;
    let s = square!({ n += 1; n });
    assert_eq!(s, 9);
}
```

## 4. Internal rule patterns

**Push-down accumulation** (muncher): recurse with an accumulator, emit at the base case. Use `@` markers to separate internal rules from user syntax.

**Incremental TT munching**: consume one `tt` at a time when the grammar is irregular. Cost: one recursion per token.

**Multiple rules for syntax variants**: order rules from most specific to least specific; put a `compile_error!` fallback last.

## 5. Macro test checklist

- [ ] Each public rule has at least one test.
- [ ] Empty input, single element, trailing comma, and multi-line invocations covered where applicable.
- [ ] Side-effecting arguments are evaluated the expected number of times.
- [ ] Operator precedence tested (`m!(1 + 2)`).
- [ ] Macro used from another crate or module in `tests/` to check `$crate` paths.
- [ ] `no_std` build checked if the crate supports it.
- [ ] Compile-fail cases checked with `trybuild` or annotated `compile_fail` doctests.
- [ ] Public macros documented with examples; helpers marked `#[doc(hidden)]`.
- [ ] Edition migration (2021 -> 2024) re-tested for `expr` fragments.
