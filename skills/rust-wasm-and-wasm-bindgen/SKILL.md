---
name: rust-wasm-and-wasm-bindgen
description: Compile Rust to WebAssembly with wasm-bindgen and keep it correct, lean, and fast across the JS boundary. Use when building or reviewing a wasm32-unknown-unknown crate, when wasm-bindgen, js-sys, web-sys, or serde-wasm-bindgen exports are slow because of frequent boundary crossings or string copies, when std::time::Instant, SystemTime, std::thread, or getrandom panics or fails on wasm32, or when shrinking .wasm size with opt-level "z", LTO, wasm-opt, or twiggy.
---

# Rust WebAssembly with wasm-bindgen

## Overview

Rust compiled to `wasm32-unknown-unknown` runs in a sandbox with linear memory and no operating system. `wasm-bindgen` generates the glue that lets JavaScript call exported Rust functions and Rust call JavaScript APIs. Two costs dominate most problems: crossing the JS/WASM boundary (each call and each string or object conversion copies or translates data) and standard-library features that assume an OS (clocks, threads, files, OS randomness). Binary size is the third common constraint, because `.wasm` is downloaded.

**Core principle:** design the exported API as coarse as possible, keep hot data inside WASM memory, and replace OS-dependent std APIs with web equivalents explicitly.

## When to Use

- Creating or maintaining a crate targeting `wasm32-unknown-unknown` with `wasm-bindgen`.
- Exported functions are called in tight loops from JavaScript, or strings and objects are converted on every call.
- Runtime panics such as "time not implemented on this platform", "operation not supported on this platform", or getrandom build/runtime errors on wasm32.
- A `.wasm` file is over its size budget or grew after a dependency change.
- Passing structured data between JS and Rust with `serde-wasm-bindgen`, or calling DOM/JS APIs via `web-sys`/`js-sys`.

**When NOT to use:**

- The target is `wasm32-wasip1`/`wasm32-wasip2` (WASI). Those have different OS-like APIs and tooling; only the size advice carries over.
- The code runs natively and is not compiled to WASM.
- The goal is native binary size only; use a native size workflow.

## Workflow

```text
1. INSPECT   -> crate type, target, wasm-bindgen version, bundler/runtime, size budget
2. BUILD     -> cargo build --target wasm32-unknown-unknown; run wasm-bindgen or wasm-pack
3. BOUNDARY  -> list exports; count calls per frame/request; find per-element crossings
4. PLATFORM  -> find std APIs that panic or fail on wasm32; replace with web equivalents
5. SIZE      -> baseline .wasm (raw + compressed); profile settings; wasm-opt; twiggy audit
6. VERIFY    -> run in the real JS host (browser/node) tests; re-measure size
```

### 1. Project setup

```toml
[lib]
crate-type = ["cdylib", "rlib"]

[dependencies]
wasm-bindgen = "0.2"
```

`cdylib` produces the `.wasm`; `rlib` lets native tests link the same code.

```sh
rustup target add wasm32-unknown-unknown
cargo build --release --target wasm32-unknown-unknown
# then generate JS glue with a wasm-bindgen CLI version matching the crate version
wasm-bindgen --target web --out-dir pkg target/wasm32-unknown-unknown/release/myapp.wasm
# or use wasm-pack, which drives both steps
wasm-pack build --target web --release
```

The `wasm-bindgen` CLI version must match the `wasm-bindgen` crate version in `Cargo.lock`; mismatches fail with schema errors.

### 2. Export a coarse API

```rust
use wasm_bindgen::prelude::*;

// Before: JS calls into WASM once per element
#[wasm_bindgen]
pub fn square(x: f64) -> f64 {
    x * x
}

// After: JS passes a typed array once; Rust processes the whole batch
#[wasm_bindgen]
pub fn square_all(xs: &[f64]) -> Vec<f64> {
    xs.iter().map(|x| x * x).collect()
}
```

For repeated work on the same data, keep state in a Rust object exported as a class, and expose handles instead of copying data back and forth:

```rust
use wasm_bindgen::prelude::*;

#[wasm_bindgen]
pub struct Index {
    words: Vec<String>,
}

#[wasm_bindgen]
impl Index {
    #[wasm_bindgen(constructor)]
    pub fn new(words: Vec<String>) -> Index {
        Index { words }
    }

    pub fn count_prefix(&self, prefix: &str) -> usize {
        self.words.iter().filter(|w| w.starts_with(prefix)).count()
    }
}
```

Rules:

- Prefer one call per batch/frame over many small calls.
- `&[u8]`, `&[f32]`, `Vec<u8>` cross as typed arrays and are cheaper than arrays of objects.
- Strings cross with a conversion: Rust UTF-8 to JS UTF-16 and back, plus copies. Avoid passing the same long string across the boundary repeatedly; pass it once and keep it in Rust.
- Returning `String` or `Vec<T>` copies out to JS. For large outputs read many times, consider returning a view into WASM memory only with full awareness that memory growth invalidates views.
- Use `serde-wasm-bindgen` for structured configuration or messages passed occasionally. Avoid it in per-frame hot paths; it walks every field.

```rust
use serde::{Deserialize, Serialize};
use wasm_bindgen::prelude::*;

#[derive(Deserialize, Serialize)]
pub struct Options {
    pub width: u32,
    pub case_sensitive: bool,
}

#[wasm_bindgen]
pub fn configure(options: JsValue) -> Result<JsValue, JsValue> {
    let opts: Options = serde_wasm_bindgen::from_value(options)
        .map_err(|e| JsValue::from_str(&e.to_string()))?;
    serde_wasm_bindgen::to_value(&opts).map_err(|e| JsValue::from_str(&e.to_string()))
}
```

Boundary details: [references/wasm-boundary-and-traps.md](references/wasm-boundary-and-traps.md).

### 3. Handle platform gaps on wasm32-unknown-unknown

| std API | On wasm32-unknown-unknown | Use instead |
|---|---|---|
| `std::time::Instant::now()` | panics ("time not implemented on this platform") | `web_sys::Performance::now()`, a JS-backed time crate, or pass timestamps in from JS |
| `std::time::SystemTime::now()` | panics | `js_sys::Date::now()` (milliseconds since epoch) |
| `std::thread::spawn`, `thread::sleep` | unsupported / panics | stay single-threaded, use async + JS promises, or a threads-enabled WASM build with the required headers |
| `std::fs` | fails | JS passes file bytes in; use browser storage APIs via `web-sys` |
| OS randomness (`getrandom`) | build error or runtime failure without a JS backend | enable getrandom's JS feature (see below) |
| `std::net` | unsupported | `fetch`, `WebSocket` via `web-sys` |

```rust
// Wall-clock milliseconds from JS
pub fn now_ms() -> f64 {
    js_sys::Date::now()
}
```

Randomness:

getrandom 0.2:

```toml
[dependencies]
getrandom = { version = "0.2", features = ["js"] }
```

getrandom 0.3 and 0.4:

```toml
[dependencies]
getrandom = { version = "0.3", features = ["wasm_js"] }
```

On current getrandom 0.3 and 0.4 releases the `wasm_js` feature alone enables the JS backend on `wasm32-unknown-unknown`; the `RUSTFLAGS='--cfg getrandom_backend="wasm_js"'` setting was required only by an early 0.3 release and now does nothing. The API also changed: 0.2 exposes `getrandom::getrandom(&mut buf)`, while 0.3 and 0.4 expose `getrandom::fill(&mut buf)`.

Check which getrandom versions are in `Cargo.lock` (`cargo tree -i getrandom`); transitive dependencies may pull in either.

Panics: by default a panic aborts with a generic `RuntimeError` and no message. `console_error_panic_hook` prints the panic message and location to the console; enable it in development builds or behind a feature, and leave it out of size-critical production builds unless diagnostics justify the bytes.

```rust
use wasm_bindgen::prelude::*;

#[wasm_bindgen(start)]
pub fn start() {
    #[cfg(debug_assertions)]
    console_error_panic_hook::set_once();
}
```

`#[wasm_bindgen(start)]` runs when the module is initialised; use it for one-time setup, not heavy work.

### 4. Errors across the boundary

Return `Result<T, JsError>` or `Result<T, JsValue>` from exported functions so Rust errors become JavaScript exceptions instead of panics.

```rust
use wasm_bindgen::prelude::*;

#[wasm_bindgen]
pub fn parse_port(text: &str) -> Result<u16, JsError> {
    text.parse::<u16>().map_err(|e| JsError::new(&format!("invalid port: {e}")))
}
```

Do not `unwrap` on input that comes from JavaScript.

### 5. Shrink the .wasm

```sh
ls -l target/wasm32-unknown-unknown/release/myapp.wasm
gzip -c target/wasm32-unknown-unknown/release/myapp.wasm | wc -c   # transfer size
```

```toml
[profile.release]
opt-level = "z"      # or "s"; measure both
lto = true
codegen-units = 1
panic = "abort"
strip = "debuginfo"
```

```sh
wasm-opt -Oz -o pkg/myapp_bg.opt.wasm pkg/myapp_bg.wasm
twiggy top -n 30 pkg/myapp_bg.wasm
twiggy dominators pkg/myapp_bg.wasm
```

Size levers, in rough order of payoff: remove unused dependencies and default features, reduce formatting and panic messages if the budget demands it, release profile settings, then `wasm-opt`. Measure raw and compressed size after each change. Details: [references/wasm-size-and-tooling.md](references/wasm-size-and-tooling.md).

### 6. Verify in the host

```sh
wasm-pack test --headless --firefox   # or --chrome / --node
wasm-pack test --node
```

`wasm-bindgen-test` runs tests inside the JS host, which is the only place platform behaviour (time, randomness, DOM) is real. Native `cargo test` still covers pure logic.

## Anti-patterns

- Exporting fine-grained functions that JS calls per element or per pixel.
- Sending large strings or JSON back and forth every frame instead of keeping state in Rust.
- Using `serde-wasm-bindgen` for hot-path numeric data that could be a typed array.
- Calling `Instant::now()` in shared code and discovering the panic only in the browser.
- Adding getrandom without its JS backend and hitting a build error late in CI.
- Shipping `console_error_panic_hook` in production without deciding it is worth the size.
- Using `wasm-bindgen` CLI and crate versions that differ.
- Measuring size only before `wasm-opt` or only uncompressed when the server compresses.
- `unwrap()` on JS-provided input, producing opaque `RuntimeError` traps.

## Stop Rules

- **Stop and ask** before changing the exported JS API (names, signatures, data shapes) of a published package.
- **Stop and ask** before enabling WASM threads, which require cross-origin isolation headers and toolchain support.
- **Stop and report** when size or a platform gap comes from a dependency you may not change or replace.
- **Do not add `unsafe`** to avoid copies across the boundary without a documented safety case and review.
- **Do not claim** speed or size improvements without measuring in the target host.
- **Stop** when the module runs in its real host without traps, exported APIs are coarse enough for the workload, and size is within budget.

## Verification Checklist

- [ ] Target `wasm32-unknown-unknown`, `crate-type` includes `cdylib`
- [ ] `wasm-bindgen` CLI version matches the crate version
- [ ] Exported API is batch/coarse; boundary crossings counted for the hot path
- [ ] String and serde conversions on hot paths justified or removed
- [ ] No `Instant`/`SystemTime`/`thread`/filesystem calls that trap on wasm32
- [ ] getrandom JS backend enabled if randomness is used
- [ ] JS-provided input handled with `Result`, not `unwrap`
- [ ] Size measured raw and compressed, before and after changes
- [ ] Host tests (`wasm-pack test` or equivalent) pass
