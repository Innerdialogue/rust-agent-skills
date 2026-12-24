# Runtime Base and Verification Checklist

## 1. Base image comparison

| Check | `distroless/cc-debian12:nonroot` | `distroless/static-debian12:nonroot` | `scratch` | `debian:bookworm-slim` |
|-------|------|------|------|------|
| Dynamic glibc binary runs | Yes | No | No | Yes |
| Static musl binary runs | Yes | Yes | Yes | Yes |
| CA certificates included | Yes | Yes | No | Install `ca-certificates` |
| tzdata included | Yes | Yes | No | Install `tzdata` if needed |
| Shell / package manager | No | No | No | Yes |
| `/etc/passwd` present | Yes | Yes | No | Yes |
| Default user | nonroot (65532) | nonroot (65532) | root unless `USER` set | root unless `USER` set |
| Relative size | Small | Smaller | Smallest (binary only) | Larger |

Image sizes vary by architecture and release; measure rather than assume.

## 2. Static vs dynamic check

```sh
# In the builder stage or on the host:
ldd target/release/acme-server
file target/release/acme-server
```

- "statically linked" / "not a dynamic executable": `scratch` or `static` distroless are candidates.
- Lists `libc.so.6`, `libgcc_s.so.1`: use `distroless/cc` or `debian-slim`.
- Lists `libssl.so`/`libcrypto.so`: either keep a base that has them, or switch the TLS stack to rustls.

## 3. Non-root checklist

- [ ] `USER` is numeric (`65532:65532`, `10001:10001`).
- [ ] Service listens on a port >= 1024.
- [ ] Writable paths (data dir, temp files, SQLite DB) are owned by that UID or mounted with suitable permissions.
- [ ] No step after `USER` needs root (package installs, `chown`); do those before switching user.
- [ ] Orchestrator settings (`runAsNonRoot: true`, `readOnlyRootFilesystem: true`) are compatible; with a read-only root filesystem, mount a writable volume or `tmpfs` for temp data.

## 4. TLS and time checklist

- [ ] Outbound HTTPS works inside the container (TLS handshake succeeds).
- [ ] If using system roots: CA bundle exists at the expected path.
- [ ] If using `webpki-roots`: no system dependency needed.
- [ ] Local-time or named-timezone formatting produces correct results; if not, add tzdata or set `TZ`.

## 5. Verification commands

```sh
docker build -t acme-server:test .
docker image ls acme-server:test                       # size
docker image inspect acme-server:test --format '{{.Config.User}} | {{.Config.Entrypoint}}'
docker history acme-server:test                        # layer sizes
docker run --rm -p 8080:8080 acme-server:test           # startup
docker run --rm --user 0 --entrypoint id acme-server:test  # only if a shell/id exists
```

Cache check: edit one file under `src/`, rebuild, and confirm the `cargo chef cook` step shows `CACHED`.

Optional hardening at runtime (deployment side):

```sh
docker run --read-only --cap-drop=ALL --security-opt=no-new-privileges -p 8080:8080 acme-server:test
```

## 6. Health checks without a shell

Add a subcommand to the binary and call it directly:

```dockerfile
HEALTHCHECK --interval=30s --timeout=3s --retries=3 \
  CMD ["/usr/local/bin/acme-server", "healthcheck"]
```

```rust
fn main() {
    if std::env::args().nth(1).as_deref() == Some("healthcheck") {
        std::process::exit(if healthy() { 0 } else { 1 });
    }
    run_server();
}

fn healthy() -> bool {
    // e.g. open a TCP connection to the local listen port, or check readiness state.
    std::net::TcpStream::connect("127.0.0.1:8080").is_ok()
}

fn run_server() {}
```

Many orchestrators ignore Dockerfile `HEALTHCHECK` and use their own probes; configure those instead.

## 7. Reporting

Report for each item: Passed, Failed, or Not run, with the command used. Never report an image as verified if the build or run was not executed.
