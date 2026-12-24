# `#[cfg]` Isolation Patterns

## Recommended Module Split

Keep OS-specific code in a private `sys` module so the rest of the crate stays 100% platform-neutral:

```rust
mod sys {
    #[cfg(unix)]
    mod unix;
    #[cfg(unix)]
    pub use unix::*;

    #[cfg(windows)]
    mod windows;
    #[cfg(windows)]
    pub use windows::*;

    #[cfg(not(any(unix, windows)))]
    compile_error!("Unsupported target OS: expected unix or windows");
}
```

## Dependency Gating in `Cargo.toml`

Only pull OS-specific crates on the targets that need them:

```toml
[target.'cfg(unix)'.dependencies]
libc = "0.2"

[target.'cfg(windows)'.dependencies]
windows-sys = { version = "0.59", features = ["Win32_System_Console"] }
```

## Cross-Target Verification

- If extra `rustup` targets are installed, run `cargo check --target x86_64-pc-windows-gnu` or `cargo check --target aarch64-apple-darwin` to catch `#[cfg]` compile errors early.
- If cross targets are not installed locally, explicitly mark cross-OS checks `Not run` and recommend CI matrix testing (`ubuntu-latest`, `macos-latest`, `windows-latest`).
