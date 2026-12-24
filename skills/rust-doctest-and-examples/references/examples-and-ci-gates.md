# Structuring `examples/` and CI Gates

## Directory Layout

- Single-file example: `examples/basic_usage.rs` -> run with `cargo run --example basic_usage`.
- Multi-file example: `examples/full_server/main.rs` (+ sibling modules) -> run with `cargo run --example full_server`.

## Feature-Gated Examples in `Cargo.toml`

Always declare `required-features` when an example depends on optional crate features so `cargo test --all-targets` does not break under default features:

```toml
[[example]]
name = "async_stream"
required-features = ["async"]
```

## Doc-Test and Example CI Gate Matrix

```bash
# 1. Compile and execute all doc-tests
cargo test --doc --all-features

# 2. Verify all examples compile under default and all features
cargo check --examples
cargo check --examples --all-features

# 3. Verify rustdoc builds cleanly with zero warnings or broken intra-doc links
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps --all-features
```

Tip: In Rust 2024 edition crates, rustdoc merges standalone doc-tests into a single binary by default (faster CI runs!). Keep doc-tests free of process-global mutations (like `std::env::set_var`) so merged doc-tests never interfere with each other.
