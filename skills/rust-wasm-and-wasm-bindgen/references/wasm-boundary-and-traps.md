# WASM Boundary Costs and Platform Traps

Reference for [../SKILL.md](../SKILL.md).

## How values cross the JS/WASM boundary

| Rust type at export | JS side | Cost notes |
|---|---|---|
| `u32`, `i32`, `f64`, `bool` | number / boolean | Cheap; passed directly |
| `u64`, `i64` | `bigint` | Conversion overhead; avoid in hot loops if `f64` is safe |
| `&str`, `String` | string | UTF-8 <-> UTF-16 transcoding plus copies |
| `&[u8]`, `Vec<u8>` | `Uint8Array` | Copy into/out of WASM memory; cheap per byte |
| `&[f32]`, `Vec<f64>` etc. | typed array | Copy; good for numeric batches |
| `Vec<String>` | `Array<string>` | Per-element string conversion |
| `JsValue` | any JS value | Handle only; reading fields calls into JS |
| `Result<T, E>` | value or thrown exception | Preferred for fallible exports |
| exported struct (`#[wasm_bindgen]`) | JS class wrapping a pointer | JS must call `.free()` or rely on explicit disposal; leaks otherwise |

## Reducing crossings

1. **Batch:** replace N calls with one call taking a slice or typed array.
2. **Keep state:** construct an exported Rust object once; call methods that operate on internal data.
3. **Move loops into Rust:** if JS loops over data and calls Rust each iteration, move the loop.
4. **Avoid string round-trips:** pass identifiers once, then use integer handles.
5. **Avoid callbacks in inner loops:** calling a JS closure from Rust for every element pays a crossing each time.

### Before / after: per-element callback

```rust
use wasm_bindgen::prelude::*;

// Before: Rust calls back into JS for every item
#[wasm_bindgen]
pub fn for_each_len(items: Vec<String>, cb: &js_sys::Function) {
    for s in &items {
        let _ = cb.call1(&JsValue::NULL, &JsValue::from(s.len() as u32));
    }
}

// After: compute in Rust, return one typed array
#[wasm_bindgen]
pub fn all_lens(items: Vec<String>) -> Vec<u32> {
    items.iter().map(|s| s.len() as u32).collect()
}
```

### Strings

- JS strings are UTF-16; Rust strings are UTF-8. Every crossing converts.
- `String::len()` in Rust counts bytes; JS `length` counts UTF-16 code units. Do not assume they match.
- For text-heavy processing, pass the text once as bytes (`Uint8Array` of UTF-8) if the JS side can provide it, and keep results in Rust until needed.

## Platform trap catalogue

| Symptom | Likely cause | Fix |
|---|---|---|
| Panic: "time not implemented on this platform" | `Instant::now()` or `SystemTime::now()` | Use `performance.now()` / `Date.now()` via `web-sys`/`js-sys`, or a crate that supports wasm32 |
| Panic: "operation not supported on this platform" | threads, sleep, or other OS calls | Remove the OS dependency or redesign around async JS |
| Build error mentioning getrandom and wasm32-unknown-unknown | getrandom lacks a JS backend | Enable the `js` feature (0.2) or the `wasm_js` feature (0.3/0.4) |
| `RuntimeError: unreachable` with no message | panic without a panic hook | Enable `console_error_panic_hook` in dev to see the message |
| Link or schema error from `wasm-bindgen` CLI | CLI/crate version mismatch | Install the CLI version equal to the crate version in `Cargo.lock` |
| `memory access out of bounds` after calling into WASM | JS kept a typed-array view while WASM memory grew | Re-create views after any call that may allocate |

## Time example

```rust
use wasm_bindgen::prelude::*;

#[wasm_bindgen]
pub fn elapsed_ms(start: f64) -> f64 {
    // performance.now() is monotonic and available in browsers and workers
    let perf = web_sys::window()
        .and_then(|w| w.performance())
        .map(|p| p.now())
        .unwrap_or_else(js_sys::Date::now);
    perf - start
}
```

`web-sys` features must be enabled for each API used:

```toml
[dependencies]
web-sys = { version = "0.3", features = ["Window", "Performance"] }
js-sys = "0.3"
```

## Randomness example

```rust
// getrandom 0.2
pub fn random_u32() -> Result<u32, getrandom::Error> {
    let mut buf = [0u8; 4];
    getrandom::getrandom(&mut buf)?;
    Ok(u32::from_le_bytes(buf))
}
```

```rust
// getrandom 0.3 / 0.4
pub fn random_u32() -> Result<u32, getrandom::Error> {
    let mut buf = [0u8; 4];
    getrandom::fill(&mut buf)?;
    Ok(u32::from_le_bytes(buf))
}
```

Return `Result` so a host without `crypto.getRandomValues` produces an error instead of a panic.

## Testing traps

- Native `cargo test` does not exercise wasm32 platform behaviour. Run host tests:

```rust
#[cfg(test)]
mod tests {
    use wasm_bindgen_test::*;

    #[wasm_bindgen_test]
    fn clock_does_not_trap() {
        let _ = js_sys::Date::now();
    }
}
```

```sh
wasm-pack test --node
wasm-pack test --headless --chrome
```
