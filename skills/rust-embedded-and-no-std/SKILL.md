---
name: rust-embedded-and-no-std
description: Use this when writing or porting #![no_std] and embedded Rust crates—using core vs alloc, fixed-capacity collections (heapless), panic-free code paths, and gating std behind an additive std feature.
---

# Rust Embedded and `no_std`

Keep `#![no_std]` crates portable across microcontrollers, kernels, WASM, and standard hosts by building on `core`, making `alloc` and `std` strictly additive Cargo features, using fixed-capacity collections where no heap exists, and eliminating panicking code paths.

## When to Use (and When Not To)

- **Use this skill** when designing a `#![no_std]` library, porting a crate to embedded targets, replacing `Vec`/`String` with `heapless` fixed-capacity buffers, stripping panic branches for firmware size/reliability, or fixing feature-flag unification bugs.
- **Do not use this skill** for:
  - Desktop/server filesystem, process, or OS-portability work (use `rust-cross-platform-portability`).
  - General error-handling design in `std` applications (use `rust-error-handling`).
  - Low-level `unsafe` / FFI soundness audits (use `rust-unsafe-and-ffi`).

## Core Rules

1. **Declare `#![no_std]` at crate root and gate `std` behind an additive feature.** Use `#![cfg_attr(not(feature = "std"), no_std)]` (never a negative `no_std` feature, because Cargo features must be additive across the dependency graph). See [references/no-std-crate-layout.md](references/no-std-crate-layout.md).
2. **Import from `core::*` (and `alloc::*` under `#[cfg(feature = "alloc")]`) instead of `std::*`.** Prefer `core::fmt`, `core::result`, `core::slice`, and `core::error::Error` (stable since Rust 1.81) so the crate compiles identically with or without `std`.
3. **Disable default features on dependencies and re-enable `std` conditionally.** In `Cargo.toml`, set `default-features = false` on every dependency that defaults to `std`, and forward `std = ["dep/std"]` cleanly.
4. **Use fixed-capacity collections (`heapless::Vec`, `heapless::String`, arrays) when no allocator is available.** Handle capacity exhaustion explicitly via `Result` instead of panicking or assuming an unbounded heap. See [references/panic-free-and-fixed-capacity.md](references/panic-free-and-fixed-capacity.md).
5. **Eliminate panics on embedded hot paths.** Avoid `.unwrap()`, `.expect()`, unchecked slice indexing (`buf[i]`), and overflowing arithmetic; use `.get()`, `checked_add`, `saturating_sub`, and `Result` so firmware stays deterministic and avoids bloating flash with panic formatting tables.

## Concrete Before / After Patterns

### Additive `std` Feature and `core` Imports

**Before (breaks `no_std` builds and uses anti-pattern negative feature):**
```rust
// Cargo.toml had: features = { no_std = [] }  <-- BROKEN under feature unification!
use std::fmt;
use std::vec::Vec;

pub fn collect_even(nums: &[u32]) -> Vec<u32> {
    nums.iter().copied().filter(|n| n % 2 == 0).collect()
}
```

**After (`#![no_std]`, additive `std`/`alloc`, fixed-capacity `core` API):**
```rust
#![cfg_attr(not(feature = "std"), no_std)]

#[cfg(feature = "alloc")]
extern crate alloc;

use core::fmt;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BufferError {
    CapacityExceeded,
}

impl fmt::Display for BufferError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("fixed buffer capacity exceeded")
    }
}

impl core::error::Error for BufferError {}

/// Panic-free, heap-free filter into a caller-provided fixed buffer.
pub fn collect_even_into(nums: &[u32], out: &mut [u32]) -> Result<usize, BufferError> {
    let mut written = 0;
    for &n in nums {
        if n % 2 == 0 {
            let slot = out.get_mut(written).ok_or(BufferError::CapacityExceeded)?;
            *slot = n;
            written += 1;
        }
    }
    Ok(written)
}
```

## Anti-Patterns & Stop Rules

- **Defining a `no_std` feature flag**—Cargo unifies features across the dependency graph; if one crate enables `default` (`std`) and another enables `no_std`, the build breaks. Always make `std` and `alloc` additive.
- **Forgetting `default-features = false` on dependencies**—silently pulls in `std` and breaks bare-metal targets.
- **Testing only with default features**—always verify `cargo check --no-default-features` (and `--no-default-features --features alloc` if supported) in addition to `cargo test`.
- **Putting `#[panic_handler]` inside a library crate**—only binary/firmware crates define the global `#[panic_handler]` (e.g. `panic-halt`, `panic-probe`, `panic-reset`).
- **Verification & Budget Mode:** Run `cargo check --no-default-features` and `cargo test` on host; run `cargo check --target <embedded-triple>` only if the target is installed, otherwise mark bare-metal target checks `Not run`.

## References

- [references/no-std-crate-layout.md](references/no-std-crate-layout.md) — `Cargo.toml` feature wiring, `core` vs `alloc` vs `std` layering, and verification commands.
- [references/panic-free-and-fixed-capacity.md](references/panic-free-and-fixed-capacity.md) — Eliminating panic branches, `heapless` collections, and embedded panic handler choices.
