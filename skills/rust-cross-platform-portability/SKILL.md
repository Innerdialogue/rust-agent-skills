---
name: rust-cross-platform-portability
description: Use this when writing or auditing portable Rust code across Linux, macOS, and Windows—handling path separators, line endings, filesystem case sensitivity, std::env::consts, and clean #[cfg(unix)] / #[cfg(windows)] isolation.
---

# Rust Cross-Platform Portability

Write OS-agnostic Rust by default using `std::path::Path`, `std::env::consts`, and platform-neutral APIs, and isolate any unavoidable OS-specific code behind small, cohesive `#[cfg(unix)]` / `#[cfg(windows)]` modules.

## When to Use (and When Not To)

- **Use this skill** when making a Linux-developed crate work reliably on macOS and Windows, fixing path separator or CRLF test failures, isolating Unix-only syscalls, or auditing portability before a release.
- **Do not use this skill** for:
  - Security-focused path traversal or symlink-escape prevention (use `rust-filesystem-and-path-safety`).
  - Writing `#![no_std]` / bare-metal embedded crates (use `rust-embedded-and-no-std`).
  - Process spawning or signal handling specifics (use `rust-process-and-signal-handling`).

## Core Rules

1. **Never hardcode `/` or `\` for filesystem paths.** Build paths with `Path::join` / `PathBuf::push`, parse them with `Path::components()`, and use `std::path::MAIN_SEPARATOR` if you must inspect separators. See [references/platform-pitfalls-matrix.md](references/platform-pitfalls-matrix.md).
2. **Handle both `\n` and `\r\n` when parsing text.** `str::lines()` strips both `\n` and `\r\n`, whereas `split('\n')` leaves stray `\r` on Windows files. Do not assert exact `\n` byte equality on external tool output without normalizing line endings.
3. **Never assume case-sensitive filesystems or Unix permissions.** macOS (APFS default) and Windows (NTFS) are case-insensitive; do not create files differing only in case (`Config.toml` vs `config.toml`), and do not assume Unix `0o755` mode bits exist outside `#[cfg(unix)]`.
4. **Use `std::env::consts` instead of hardcoding OS names or extensions.** Use `EXE_SUFFIX` (`".exe"` on Windows, `""` on Unix), `DLL_SUFFIX`, `OS`, and `ARCH`.
5. **Isolate `#[cfg(unix)]` / `#[cfg(windows)]` behind small internal modules with a shared safe signature.** Avoid scattering `#[cfg(...)]` inside business logic or leaking `std::os::unix` types into public APIs. See [references/cfg-gating-patterns.md](references/cfg-gating-patterns.md).

## Concrete Before / After Patterns

### Portable Path Construction and Line-Ending Handling

**Before (breaks on Windows paths and CRLF files):**
```rust
fn load_config_lines(dir: &str) -> std::io::Result<Vec<String>> {
    let path = format!("{dir}/sub/config.txt");
    let text = std::fs::read_to_string(path)?;
    Ok(text.split('\n').map(String::from).collect())
}
```

**After (`Path::join` + `str::lines()`):**
```rust
use std::path::Path;

fn load_config_lines(dir: &Path) -> std::io::Result<Vec<String>> {
    let path = dir.join("sub").join("config.txt");
    let text = std::fs::read_to_string(path)?;
    Ok(text.lines().map(String::from).collect())
}
```

### Isolating Platform-Specific Code Behind a Clean Module

**Before (Unix-only import breaks Windows compilation):**
```rust
use std::fs::File;
use std::os::unix::fs::PermissionsExt;

pub fn make_executable(file: &File) -> std::io::Result<()> {
    let mut perms = file.metadata()?.permissions();
    perms.set_mode(0o755);
    file.set_permissions(perms)
}
```

**After (explicit `#[cfg(unix)]` with documented non-Unix fallback):**
```rust
use std::fs::File;
use std::io;

#[cfg(unix)]
pub fn make_executable(file: &File) -> io::Result<()> {
    use std::os::unix::fs::PermissionsExt;
    let mut perms = file.metadata()?.permissions();
    perms.set_mode(perms.mode() | 0o111);
    file.set_permissions(perms)
}

#[cfg(not(unix))]
pub fn make_executable(_file: &File) -> io::Result<()> {
    // Executability on Windows is determined by file extension (PATHEXT), not mode bits.
    Ok(())
}
```

## Anti-Patterns & Stop Rules

- **Assuming `HOME` env var exists on Windows** (Windows uses `USERPROFILE` / Known Folders)—use the `directories` crate for config/cache/data directories.
- **Hardcoding `/tmp`**—use `std::env::temp_dir()` or the `tempfile` crate.
- **Comparing paths with `path.to_str() == Some("a/b")` in tests**—construct expected paths with `PathBuf::from("a").join("b")` so tests pass on Windows too.
- **Using `std::os::unix::*` without `#[cfg(unix)]`**—fails to compile on Windows immediately.
- **Verification & Budget Mode:** Run `cargo check` (and `cargo check --target <triple>` if target toolchains are installed). Never claim Windows/macOS compatibility was verified if only Linux was tested—mark cross-target checks `Not run` when targets are unavailable.

## References

- [references/platform-pitfalls-matrix.md](references/platform-pitfalls-matrix.md) — Side-by-side Linux, macOS, and Windows differences for paths, FS, env, and processes.
- [references/cfg-gating-patterns.md](references/cfg-gating-patterns.md) — Structuring `sys/unix.rs` + `sys/windows.rs` modules and cross-target `cargo check` workflows.
