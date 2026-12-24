# Rust TDD Test Surfaces

## Choosing a surface

| Contract | Surface | Why |
|---|---|---|
| Module logic, `pub(crate)` helpers | Unit tests in `#[cfg(test)] mod tests` | Can reach private items when that is genuinely the unit |
| Public behaviour | Integration tests in `tests/` | Compiled as an external crate; only the public API is visible |
| Public API ergonomics and examples | Doc-tests (`cargo test --doc`) | Examples are compiled and run as user code |
| "Must not compile" rules | `compile_fail` doc-tests, `trybuild`-style harnesses (external, optional) | The absence of compilation is the assertion |
| Auto traits and bounds | Compile-time helper functions in tests | `Send`/`Sync`/trait bounds are checked by the compiler |

## Unit tests

```rust
#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn empty_input_returns_none() {
        assert_eq!(first_word(""), None, "empty input has no first word");
    }
}
```

Use unit tests for focused logic. Avoid asserting on private representation that a refactor could legitimately change.

## Integration tests

Each file in `tests/` is its own crate. Shared helpers go in `tests/common/mod.rs` (not `tests/common.rs`, which would be treated as a test crate). Run one: `cargo test --test <file_stem>`.

Keep the red and green versions of a suite identical: the test is the specification, the implementation changes.

## Doc-tests

Doc-tests live in `///` comments. They run with `cargo test --doc` and are skipped by `cargo test --lib` and `cargo test --tests`, so a green `cargo test --lib` does not prove the documented example works. Always include `cargo test --doc` in the green gate for public API changes.

Useful attributes:

- `ignore`: do not use to silence a failing example; fix the example or the code.
- `no_run`: compiles but does not run (for examples that need external resources).
- `compile_fail`: the example must fail to compile.
- `should_panic`: the example must panic.

Hidden lines starting with `#` set up examples without showing them in docs.

## Compile-time type contracts

```rust
#[cfg(test)]
mod contracts {
    fn assert_send<T: Send>() {}
    fn assert_sync<T: Sync>() {}

    #[test]
    fn handle_is_send_and_sync() {
        assert_send::<crate::Handle>();
        assert_sync::<crate::Handle>();
    }
}
```

Other contracts:

- **Sealed traits**: downstream crates cannot implement the trait; prove it with a `compile_fail` doc-test.
- **Typestates**: methods exist only in certain states; a `compile_fail` doc-test shows the invalid transition is rejected.
- **Validated constructors**: private fields plus a constructor returning `Result` keep invalid values unrepresentable.
- **`#[must_use]`**: warns when a result is ignored; check with `-D warnings` if the project treats it as an error.

When a contract test is expected to fail to compile, run that target alone (`cargo test --no-run --test <name>`) and check a stable part of the diagnostic, such as the error code (`error[E0277]`) and the trait name.
