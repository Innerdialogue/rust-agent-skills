---
name: rust-doctest-and-examples
description: Write runnable Rust doc-tests (///) and Cargo examples/ that stay accurate in CI — hide setup boilerplate cleanly with '# ', use no_run/compile_fail/ignore honestly, handle Result with '?' instead of unwrap, and enforce cargo test --doc and cargo build --examples --all-features. Use when documenting public APIs, adding crate examples, or fixing broken rustdoc examples.
---

# Rust Doc-Tests and Examples

Rustdoc compiles and executes code blocks in `///` and `//!` comments by default. Treat doc-tests and `examples/*.rs` as first-class, CI-verified public API tests — never let documentation drift from the real crate interface.

## When to Use (and When Not To)

**Use when:**
- Documenting public crates, modules, structs, traits, and functions with `# Examples` sections.
- Adding end-to-end runnable programs under `examples/` to demonstrate real usage or optional Cargo features.
- Auditing existing docs that silently drifted because of overused `ignore` tags or unbuilt `examples/`.

**Do not use when:**
- Testing private/internal helpers — doc-tests compile as an external crate and can only access `pub` items (use `#[cfg(test)] mod tests` for internals).
- Writing exhaustive edge-case matrices or slow stress tests — keep doc-tests short, idiomatic, and focused on typical API usage.

## Core Rules

1. **Default to runnable doc-tests (plain ```rust or ```).** Every public API example should compile *and* execute with `assert_eq!` / `assert!` so rustdoc verifies both the signature and the documented behavior.
2. **Hide boilerplate with `# `, never hide the API call itself.** Use `# ` lines to hide setup (imports, `fn main() -> Result<..., ...>`, temp dirs) so rendered docs stay concise while the hidden code still compiles and runs.
3. **Prefer `?` with a hidden `Result` wrapper over `.unwrap()`.** Teaching users `.unwrap()` in public docs encourages panicking production code; wrap fallible examples in a hidden `fn main() -> Result<(), Box<dyn std::error::Error>>` and end with `# Ok(())`.
4. **Use `no_run`, `compile_fail`, and `ignore` honestly.**
   - `no_run`: compiles in `cargo test --doc`, skips execution. Use for examples that bind network ports, touch real URLs, or loop forever.
   - `compile_fail`: asserts the snippet fails to compile. Always pair with a specific error code (e.g., `compile_fail,E0382`) or clear comment explaining *why* it must fail.
   - `ignore`: neither compiles nor runs. Almost never justified — prefer `no_run` or `text` for non-Rust pseudo-code.
5. **Keep `examples/` compiling in CI across features.** Declare `required-features` in `Cargo.toml` for feature-gated examples and run `cargo build --examples --all-features` (or `cargo test --examples --all-features`) in CI.
6. **Remember doc-tests only run on library targets.** Binary-only crates (`src/main.rs` with no `src/lib.rs`) do not run `cargo test --doc`. Put reusable documented APIs in `src/lib.rs`.

## Before / After

### Bad: `ignore` hides bitrot, `.unwrap()` in docs, no assertion

```rust
/// Parses a port number from a string.
///
/// ```ignore
/// let p = my_crate::parse_port("8080").unwrap();
/// println!("{p}");
/// ```
pub fn parse_port(input: &str) -> Result<u16, ParsePortError> {
    // ...
    # unimplemented!()
}
```

### Good: runnable, clean rendered output, uses `?` and verifies result

```rust
/// Parses a port number from a string.
///
/// # Examples
///
/// ```
/// # fn main() -> Result<(), Box<dyn std::error::Error>> {
/// let port = my_crate::parse_port("8080")?;
/// assert_eq!(port, 8080);
/// # Ok(())
/// # }
/// ```
pub fn parse_port(input: &str) -> Result<u16, ParsePortError> {
    // ...
    # unimplemented!()
}
```

### Essential Commands

```bash
# Run all doc-tests
cargo test --doc

# Run a single doc-test by item name
cargo test --doc parse_port

# Build all examples (including feature-gated ones)
cargo build --examples --all-features

# Fail on broken intra-doc links or rustdoc warnings
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps --all-features
```

## Common Anti-Patterns

- **Slapping `ignore` on a doc-test that stopped compiling.** Fix the example or use `no_run` if it only needs to skip side-effecting execution.
- **Forgetting `--doc` when running filtered test commands.** `cargo test --lib` skips all doc-tests; always include `cargo test --doc` (or bare `cargo test`) in your verification gate.
- **Writing `compile_fail` without checking why it failed.** A typo or missing import makes `compile_fail` pass for the wrong reason! Prefer `compile_fail,E0277` or `trybuild` for negative type contracts.
- **Putting `examples/` that require optional features without `required-features`.** Without `[[example]] required-features = ["..."]` in `Cargo.toml`, `cargo test --all-targets` fails under default features.
- **Writing `# ` without the trailing space (e.g., `#use foo;`) or hiding `#[derive(...)]`.** Rustdoc hides lines starting with `# ` (hash + space) or a bare `#`; attributes like `#[derive(Debug)]` are *not* hidden unless prefixed with `# #[derive(Debug)]`.

## Stop Rules

- **Stop and move the test to `tests/` or `trybuild`** if a doc-test needs >20 lines of hidden `# ` setup — the doc is becoming an unreadable integration test.
- **Stop and add `src/lib.rs`** if you are writing `///` doc-tests inside a binary-only crate — `cargo test --doc` will silently run 0 doc-tests on a pure `bin` crate.
- **Stop and verify with `RUSTDOCFLAGS="-D warnings" cargo doc --no-deps`** before finishing any public doc edits to catch broken intra-doc links and invalid attributes.

## References

- [references/doctest-attributes-and-hiding.md](references/doctest-attributes-and-hiding.md) — Complete rustdoc code-block attribute reference (`no_run`, `compile_fail`, `should_panic`, `ignore`, `edition2024`), hidden lines, and error handling patterns.
- [references/examples-and-ci-gates.md](references/examples-and-ci-gates.md) — Structuring `examples/`, configuring `required-features` in `Cargo.toml`, and CI verification commands.
