# Bloat Audit and Monomorphization

How to attribute binary bytes to crates, functions, and generic instantiations, and how to remove duplication without hurting hot paths.

## Native Audit with cargo-bloat

```sh
cargo install cargo-bloat

cargo bloat --release -n 40            # largest functions in the binary
cargo bloat --release --crates         # per-crate totals
cargo bloat --release --filter core::fmt
cargo bloat --release --filter 'serde_json'
cargo bloat --release --message-format json > bloat.json   # for diffing
```

Reading the output:

- **Function names with type parameters or hashes** that repeat with different types indicate monomorphization. Group them by the shared prefix.
- **`core::fmt`**, `core::fmt::write`, `<... as core::fmt::Debug>::fmt` indicate formatting machinery.
- **`std::backtrace`**, `rust_begin_unwind`, `__rust_start_panic` indicate panic and backtrace support.
- **A dependency crate with a large share** points to feature trimming or replacement.

Compare before and after with the same flags. `cargo-bloat` reports estimated function sizes; use file size as the final measure.

Other useful views:

```sh
nm -S --size-sort --demangle target/release/<bin> | tail -40    # largest symbols
cargo tree -d                                                  # duplicate dependency versions
cargo tree -e features -i <dependency>                         # why a dependency/feature is enabled
```

## WASM Audit with twiggy

```sh
cargo install twiggy
W=target/wasm32-unknown-unknown/release/<name>.wasm

twiggy top -n 40 $W            # largest items (functions, data)
twiggy top --retained -n 40 $W # items ranked by what they keep alive
twiggy dominators $W           # tree of retained size by dominator
twiggy monos $W                # groups of generic monomorphizations
twiggy garbage $W              # unreferenced data, if any
```

`twiggy monos` is the fastest way to confirm a monomorphization problem: a group with many instantiations and a large total is a candidate for outlining.

## Monomorphization: When to Outline

Outline when all of these hold:

1. The audit shows several instantiations of the same generic function with a large combined size.
2. Most of the body does not depend on the type parameter (it uses the parameter only through a conversion such as `as_ref()`, or through a trait method that can be dispatched dynamically).
3. The function is not on a hot path where losing inlining would exceed the speed budget.

Do not outline when there are only one or two instantiations, or when the generic body is tiny (the wrapper call can cost as much as it saves).

## Outlining Patterns

### Convert once, then call a borrowed helper

| Generic bound | Helper parameter |
|---|---|
| `P: AsRef<Path>` | `&Path` |
| `B: AsRef<[u8]>` | `&[u8]` |
| `S: AsRef<str>` / `S: Into<String>` (read-only use) | `&str` |
| `I: IntoIterator<Item = T>` | iterator collected once, or `&[T]` |

```rust
// Before: body compiled per S
pub fn parse_port<S: AsRef<str>>(s: S) -> Option<u16> {
    let s = s.as_ref().trim();
    let n: u32 = s.parse().ok()?;
    u16::try_from(n).ok().filter(|&p| p != 0)
}

// After
pub fn parse_port<S: AsRef<str>>(s: S) -> Option<u16> {
    parse_port_inner(s.as_ref())
}

fn parse_port_inner(s: &str) -> Option<u16> {
    let s = s.trim();
    let n: u32 = s.parse().ok()?;
    u16::try_from(n).ok().filter(|&p| p != 0)
}
```

### Split the generic front from the shared back

When only the first step is generic, keep it in the wrapper and pass plain data onward.

```rust
// Before
pub fn checksum<B: AsRef<[u8]>>(data: B) -> u32 {
    let bytes = data.as_ref();
    let mut acc: u32 = 1;
    for &b in bytes {
        acc = acc.wrapping_mul(31).wrapping_add(u32::from(b));
    }
    acc
}

// After
pub fn checksum<B: AsRef<[u8]>>(data: B) -> u32 {
    checksum_inner(data.as_ref())
}

fn checksum_inner(bytes: &[u8]) -> u32 {
    let mut acc: u32 = 1;
    for &b in bytes {
        acc = acc.wrapping_mul(31).wrapping_add(u32::from(b));
    }
    acc
}
```

### Dynamic dispatch for trait parameters

```rust
use std::fmt::Write;

// Before: one copy per writer type
pub fn write_row<W: Write>(w: &mut W, cells: &[&str]) -> std::fmt::Result {
    for (i, c) in cells.iter().enumerate() {
        if i > 0 {
            w.write_char(',')?;
        }
        w.write_str(c)?;
    }
    w.write_char('\n')
}

// After: shared body over &mut dyn Write
pub fn write_row<W: Write>(w: &mut W, cells: &[&str]) -> std::fmt::Result {
    write_row_inner(w, cells)
}

fn write_row_inner(w: &mut dyn Write, cells: &[&str]) -> std::fmt::Result {
    for (i, c) in cells.iter().enumerate() {
        if i > 0 {
            w.write_char(',')?;
        }
        w.write_str(c)?;
    }
    w.write_char('\n')
}
```

`dyn` works only for dyn-compatible traits (no generic methods, no `Self` by value in required methods, and so on). If the trait is not dyn-compatible, convert to a borrowed concrete type instead.

### Keep generic wrappers public and thin

Mark helper functions private (or `pub(crate)`). Use `#[inline(always)]` on the wrapper only if measurement shows the extra call matters; the wrapper is usually inlined anyway at `opt-level` 3/`"s"`.

## Formatting and Panic Machinery

Common sources and mitigations:

| Source | Mitigation | Tradeoff |
|---|---|---|
| `format!`, `write!`, `to_string()` in error paths | typed errors, `&'static str` messages | less context |
| Derived `Debug` on many types | derive only where printed, or gate behind a feature | harder debugging |
| `panic!`/`assert!` messages with formatting | plain string messages | less detail |
| Backtrace capture on panic | `panic = "abort"`, or document `RUST_BACKTRACE` cost | less diagnostics |
| `std` in WASM/`no_std` | `#![no_std]` where feasible, custom panic handler | more work, fewer APIs |

Apply these only when the audit shows they are large and the lost diagnostics are acceptable.

## Feature Trimming Checklist

- [ ] `cargo tree -e features` captured before changes
- [ ] Each `default-features = false` lists the features the code actually needs (`std`, allocator, Unicode tables)
- [ ] Tests cover behaviour that features might change (Unicode classes, time zones, TLS backends, serialization formats)
- [ ] `cargo tree -d` checked for duplicate versions
- [ ] Unused dependencies removed
- [ ] Size re-measured on the shipped artefact

## Audit Report Template

```text
Artefact: target/release/<bin> (stripped), x86_64-unknown-linux-gnu, rustc <version>
Budget:   <= <N> bytes
Baseline: <N> bytes

Top contributors (cargo bloat --release --crates):
  <crate>   <bytes>  <percent>
  ...

Findings:
  1. <function family>: <n> instantiations, <bytes> total -> outline to <helper>
  2. core::fmt: <bytes> -> <mitigation or "keep: diagnostics required">

Changes (one per measurement):
  profile lto = "thin"        <before> -> <after>
  outline parse_port          <before> -> <after>
  regex default-features off  <before> -> <after>  (reverted: Unicode classes changed)

Final: <N> bytes; tests: pass; benchmark: <within budget / not required>
```
