# Red-Green-Refactor in Cargo

## The cycle

1. **RED**: write one test for one behaviour.
2. **Verify RED**: run that test target and confirm it fails for the right reason.
3. **GREEN**: write the smallest idiomatic code that passes.
4. **Verify GREEN**: run the whole suite and the Cargo gates.
5. **REFACTOR**: improve the code without changing tests or behaviour; re-run the gates.
6. Repeat for the next behaviour.

## Commands per step

| Step | Command | Expected |
|---|---|---|
| Compile the new test | `cargo check --all-targets` (or `cargo test --no-run --test <name>`) | Compiles, or fails only with the intended contract error |
| Red, integration test | `cargo test --test <name>` | Exit 101, assertion message you wrote |
| Red, unit test | `cargo test <test_name>` | Exit 101, assertion message you wrote |
| Red, doc-test | `cargo test --doc` | Exit 101, `doctest failed` plus your assertion message |
| Red, compile-time contract | `cargo test --no-run --test <name>` or a `compile_fail` doc-test | The intended trait-bound / privacy error |
| Green | `cargo test` and `cargo test --doc` | Exit 0, no warnings |
| Green gates | `cargo check --all-targets`; `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps` | Exit 0 |
| Refactor gates | Green gates plus `cargo fmt --check` and `cargo clippy --all-targets -- -D warnings` when installed | Exit 0 |

Run each expected-fail target individually. A single `cargo test` over several targets can stop early in parallel builds, hiding one of the expected failures.

## From "does not exist" to a real red

For a brand-new public item, the first run of the new test fails to compile because the item is missing. That is not yet a behavioural red. Add only the signature:

```rust
/// Returns contiguous windows of `size` elements.
pub fn sliding_windows<T>(items: &[T], size: usize) -> Windows<'_, T> {
    let _ = (items, size);
    Windows { items, size }
}

pub struct Windows<'a, T> {
    items: &'a [T],
    size: usize,
}

impl<'a, T> Iterator for Windows<'a, T> {
    type Item = &'a [T];

    fn next(&mut self) -> Option<Self::Item> {
        let _ = (self.items, self.size);
        None
    }
}
```

Now the test compiles and fails on its assertion: that is the red proof. Keep stubs free of `todo!()` unless a panic is the expected red and you say so.

## Minimal green in Rust

- Return owned data only when the contract needs ownership; otherwise borrow.
- Use `checked_*` / `saturating_*` arithmetic when the spec mentions overflow, instead of relying on debug-only overflow panics.
- Count Unicode text by `chars()` / `char_indices()`, never by byte offsets, unless the contract is explicitly about bytes.
- Prefer `Iterator` adapters over manual index loops when they express the spec directly.
- Propagate errors with `?`; do not reach for `.unwrap()` in production code to get green.

## Safe refactor

Refactoring is behaviour-preserving only if the tests that define the behaviour stay unmodified and green. Checklist:

- Tests unchanged (`git diff --stat -- tests` shows nothing, if git is available).
- `cargo test` green, including doc-tests.
- `cargo check --all-targets` and rustdoc with `-D warnings` green.
- Public signatures unchanged unless the change is intentionally additive.
- Watch for silent contract drift: losing `Send`/`Sync` auto traits, changing `Drop` behaviour, or changing error variants.

## Worked example: bug fix (UTF-8 truncation)

Bug report: "shortening `héllo wörld` to 3 characters gives `hé...`".

1. RED: add `tests/regression.rs` with
   `assert_eq!(truncate_with_ellipsis("héllo wörld", 3), "hél...", "truncation counts characters, not bytes, and never splits a character");`
2. Verify RED: `cargo test --test regression` fails with `left: "hé..."`, `right: "hél..."`. The crate compiles; the failure is the bug.
3. GREEN: replace the byte-based limit with `text.char_indices().nth(max_chars)`.
4. Verify GREEN: `cargo test` passes all regression cases, rustdoc with `-D warnings` passes.
5. REFACTOR: simplify if needed, keeping the regression test unchanged.
