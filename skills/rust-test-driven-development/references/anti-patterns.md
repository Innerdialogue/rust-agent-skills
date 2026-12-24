# Rust TDD Anti-patterns and Rationalisations

## Anti-patterns

### Testing private internals instead of public contracts

Tests that reach into private fields or helper functions fail when the implementation is reorganised, even though behaviour is unchanged. Specify behaviour through the public API, usually from `tests/`.

### Weakening assertions or adding `#[ignore]`

Changing `assert_eq!` to a weaker check, deleting the failing case, or marking the test `#[ignore]` turns red into fake green. Fix the implementation. If the specification really changed, update the test deliberately and explain the change.

### Skipping the red proof on bug fixes

A regression test written after the fix, or never run before the fix, may not reproduce the bug. Run it on the buggy code first and keep the failing output.

### Mocks where data or a small trait suffices

Mock-heavy tests assert that calls happened, not that results are correct. Pass real values. Introduce a trait only at a real boundary such as I/O, time, or the network, and keep the fake simple and deterministic.

### Confusing "it compiles" with "it is tested"

Rust's compiler rules out many bugs, but not wrong results, off-by-one errors, byte/character confusion, or overflow policy. Compilation is a precondition, not evidence of behaviour.

### Misreading a compile error as red

A missing import, a typo in a path, or a syntax error is a broken test, not a failing specification. For a new item, add the minimal compiling stub and re-run until the failure is an assertion.

### Editing the test during green

If green is hard, the temptation is to adjust the expected value. Do not. Either the implementation is wrong or the specification was wrong; decide which explicitly.

## Rationalisations

| Excuse | Reality |
|---|---|
| "The borrow checker makes TDD slow" | Small steps keep borrow errors small and local; big-bang code produces big borrow errors |
| "I'll add tests after it compiles" | Tests written after pass immediately and never proved they can catch the bug |
| "The type system already guarantees it" | Types guarantee shape, not values; behaviour still needs tests |
| "Doc-tests are just documentation" | Doc-tests are compiled user code; they catch broken public examples |
| "It's just a one-line bug fix" | One-line fixes regress too; the regression test is cheap |
| "Manual testing in `cargo run` is enough" | Manual runs leave no record and are not repeated on the next change |
| "Deleting the code I wrote first is wasteful" | Sunk cost; untested code kept "as reference" biases the tests |

## Red flags — stop and start over

- Implementation written before any test
- Test passed on its first run
- Cannot explain why the red run failed
- `#[ignore]` added to a new or failing test
- Assertion loosened to get green
- Only `cargo check` was run before declaring done
