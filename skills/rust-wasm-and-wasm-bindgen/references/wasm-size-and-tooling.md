# WASM Size and Tooling

Reference for [../SKILL.md](../SKILL.md).

## Toolchain

| Tool | Purpose |
|---|---|
| `rustup target add wasm32-unknown-unknown` | Install the target std |
| `wasm-bindgen` CLI | Generate JS glue and transform the `.wasm`; must match crate version |
| `wasm-pack` | Build + bindgen + package for web/bundler/node |
| `wasm-opt` (Binaryen) | Post-link size/speed optimisation |
| `twiggy` | Attribute bytes to functions, crates, dominators, monomorphizations |
| `wasm-bindgen-test` | Tests in node/browser |

## Measurement

```sh
cargo build --release --locked --target wasm32-unknown-unknown
wasm-bindgen --target web --out-dir pkg target/wasm32-unknown-unknown/release/myapp.wasm
ls -l pkg/myapp_bg.wasm
gzip -9 -c pkg/myapp_bg.wasm | wc -c
# brotli if available and used by the CDN
brotli -c pkg/myapp_bg.wasm | wc -c
```

Record toolchain version, profile, whether `wasm-opt` ran, and compression. Compare like with like.

## Profile settings

```toml
[profile.release]
opt-level = "z"       # try "s" too; "z" is not always smaller
lto = true            # fat LTO; "thin" builds faster
codegen-units = 1
panic = "abort"       # removes unwinding code
strip = "debuginfo"
```

Apply one change at a time and re-measure. LTO and one codegen unit increase build time.

## wasm-opt

```sh
wasm-opt -Oz pkg/myapp_bg.wasm -o pkg/myapp_bg.wasm
# keep a copy before optimising if you need to compare
```

Pass feature flags if the build uses newer WASM proposals (for example bulk memory or SIMD); otherwise `wasm-opt` may reject the module. Use the flags matching your target features.

## twiggy audit

```sh
twiggy top -n 30 pkg/myapp_bg.wasm
twiggy top -n 30 --retained pkg/myapp_bg.wasm
twiggy dominators pkg/myapp_bg.wasm
twiggy monos pkg/myapp_bg.wasm
twiggy garbage pkg/myapp_bg.wasm
```

Look for:

- `core::fmt` and formatting code from `format!`, `Debug`, panic messages.
- Many instantiations of the same generic function (`monos`).
- Dependencies pulled in for a small feature.
- Panic and backtrace infrastructure.

## Common size reductions

| Finding | Action |
|---|---|
| Unused default features | `default-features = false` and enable only needed features |
| Heavy dependency for a small task | Replace with a smaller crate or local code if behaviour is covered by tests |
| Formatting code | Use typed errors or static messages where diagnostics allow |
| Generic duplication | Outline non-generic bodies into helper functions |
| Panic messages | `panic = "abort"`, avoid `console_error_panic_hook` in production if acceptable |
| Debug names | strip debug info; use `wasm-opt` |

```toml
# Trim features
[dependencies]
serde_json = { version = "1", default-features = false, features = ["std"] }
```

Check behaviour after disabling defaults; some defaults enable correctness-relevant features.

## Panic hook gating

```toml
[dependencies]
console_error_panic_hook = { version = "0.1", optional = true }

[features]
debug-panics = ["dep:console_error_panic_hook"]
```

```rust
pub fn init() {
    #[cfg(feature = "debug-panics")]
    console_error_panic_hook::set_once();
}
```

## Size regression guard

Add a CI step that builds the release `.wasm`, runs bindgen and `wasm-opt`, and fails if compressed size exceeds the budget. Store the measured size with the build artefacts so growth is visible over time.
