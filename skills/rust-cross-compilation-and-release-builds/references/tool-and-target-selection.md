# Tool and Target Selection

## Tool comparison

| Tool | How it works | Best for | Limitations |
| --- | --- | --- | --- |
| Native runner | Build on the target OS/arch | macOS and Windows releases; running tests on target | Needs runners for each OS/arch; emulation for foreign arch |
| `cargo-zigbuild` | Uses Zig as C compiler and linker; `cargo zigbuild` | Linux glibc with pinned minimum version, musl, cross-arch Linux from Linux/macOS; C deps without Docker | Zig must be installed; some targets/SDK-bound platforms unsupported; macOS SDK licensing still applies |
| `cross` | Runs cargo inside per-target container images | C/sys-crate heavy builds, embedded (`thumbv*`), FreeBSD, consistent CI images | Requires Docker/Podman; image pulls add time; host mounts and permissions need care |
| `cargo-xwin` | Fetches MSVC CRT/Windows SDK for cross MSVC builds | Windows MSVC binaries from Linux/macOS | Extra downloads; not all crates/build scripts behave identically |
| Manual cross GCC/MinGW | Install target toolchain, set linker in `.cargo/config.toml` | Simple pure-Rust or GNU Windows builds | Manual sysroot management for C deps |

Manual linker config example:

```toml
# .cargo/config.toml
[target.aarch64-unknown-linux-gnu]
linker = "aarch64-linux-gnu-gcc"

[target.x86_64-pc-windows-gnu]
linker = "x86_64-w64-mingw32-gcc"
```

## Decision flow

1. Is a native runner for the target OS available and fast enough? Use it.
2. Is the dependency tree pure Rust (no `-sys` crates)? Any tool works; `rustup target add` plus a suitable linker usually suffices.
3. Linux target with C deps, no Docker wanted? Use `cargo-zigbuild`.
4. Exotic or sys-crate heavy target, Docker available? Use `cross`.
5. Windows MSVC from non-Windows? Use `cargo-xwin` or a Windows runner.

## Linux libc choices

| Choice | Pros | Cons |
| --- | --- | --- |
| glibc dynamic | Best compatibility with NSS, locale, system libs | Depends on host glibc version |
| glibc with pinned older version (zigbuild `.<ver>`) | Runs on older distros | Still dynamic |
| musl static | Single portable file; works in `scratch` containers | Allocator performance; NSS differences; C deps need musl builds |

Check glibc requirement of a binary:

```bash
objdump -T target/release/my-app | grep -o 'GLIBC_[0-9.]*' | sort -Vu | tail -1
```

## musl specifics

- Install `musl-tools` for `musl-gcc` when compiling C code for musl on Debian/Ubuntu hosts.
- For `x86_64-unknown-linux-musl`, static linking is the default; for other targets check with `file`.
- TLS: prefer `rustls`. If `openssl` is unavoidable, enable vendoring:

```toml
[dependencies]
openssl = { version = "0.10", features = ["vendored"] }
```

- Allocator: benchmark before switching. `mimalloc` is a small dependency; `jemalloc` needs a C toolchain for the target.

## macOS

- `lipo` ships with Xcode command line tools.
- Cross-compiling to macOS requires the Apple SDK; distributing it outside Apple hardware is restricted by Apple's licence. Prefer macOS runners.
- Sign and notarise after combining slices.

## Windows

| Target | CRT | Notes |
| --- | --- | --- |
| `x86_64-pc-windows-msvc` | MSVC | Default; best ecosystem support |
| `aarch64-pc-windows-msvc` | MSVC | Windows on ARM |
| `x86_64-pc-windows-gnu` | MinGW | Cross from Linux with mingw-w64 |

Static CRT for MSVC (no VC runtime DLL dependency):

```toml
# .cargo/config.toml
[target.x86_64-pc-windows-msvc]
rustflags = ["-C", "target-feature=+crt-static"]
```

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `linker `...` not found` | No cross linker installed/configured | Install toolchain, set linker, or use zigbuild/cross |
| `cannot find -lssl` / `-lcrypto` | OpenSSL for target missing | Use rustls or vendored OpenSSL |
| `GLIBC_2.xx not found` at runtime | Built against newer glibc | Older build environment, zigbuild pinned glibc, or musl |
| `error: failed to run custom build command` in `-sys` crate | Build script needs target C compiler/headers | Provide target CC (`CC_<target>`), use cross/zigbuild |
| Proc-macro/build-dependency compiled for target | Misconfigured `--target` for host deps | Let Cargo handle host deps; avoid forcing `--target` globally via config unless intended |
| Binary runs on build host only | Dynamic deps on host libs | Inspect `ldd`; prefer static or vendor |
