# `no_std` Crate Layout and Feature Flags

## Standard `Cargo.toml` Feature Wiring

```toml
[features]
default = ["std"]
std = ["alloc", "serde?/std"]
alloc = ["serde?/alloc"]

[dependencies]
serde = { version = "1", default-features = false, optional = true }
heapless = { version = "0.8", default-features = false }
```

## Crate Root Header

```rust
#![cfg_attr(not(feature = "std"), no_std)]

#[cfg(feature = "alloc")]
extern crate alloc;
```

## Verification Matrix

Run all feature combinations so accidental `std` imports are caught immediately:

1. `cargo check --no-default-features` — pure `core` only
2. `cargo check --no-default-features --features alloc` — `core + alloc`
3. `cargo test` — full host unit tests (with `std`)
4. `cargo check --no-default-features --target thumbv7em-none-eabihf` — bare-metal check (when target is installed)
