---
name: rust-docker-minimal-rust-images
description: "Build small, secure production Docker images for Rust services and CLIs — use multi-stage builds with the cargo-chef planner/builder/runtime recipe so dependency layers stay cached, weigh BuildKit cache mounts against portable layer caches, pick a minimal runtime base (distroless cc/static, scratch for static musl, debian-slim), run as a non-root UID, bundle CA certificates and tzdata when needed, strip binaries, keep .dockerignore tight, and verify size, user and startup. Use when writing, reviewing or shrinking a Rust Dockerfile."
---

# Rust Docker Minimal Images

## Overview

A production Rust image should contain the compiled binary, the few runtime files it needs (CA roots, timezone data, sometimes glibc), and nothing else: no compiler, no `target/`, no source, no shell unless required. Build speed comes from separating the dependency build from the source build so a change in `src/` does not recompile every crate.

Two goals, handled separately:

1. **Fast, reproducible builds**: multi-stage Dockerfile, cargo-chef recipe, locked dependencies, pinned base images.
2. **Small, hardened runtime**: minimal base, non-root numeric UID, stripped binary, tight `.dockerignore`, verified at the end.

## When to Use (and When Not To)

Use this skill when:

- Writing or reviewing a Dockerfile for a Rust binary, service, or CLI.
- Docker builds recompile all dependencies on every source change, or CI image builds are slow.
- The image is large (hundreds of MB to GB) because it ships the Rust toolchain or Debian build tools.
- The container runs as root, fails TLS with "certificate verify failed", shows wrong local times, or cannot start on `scratch`/`distroless`.
- Shrinking image size or hardening a container for deployment.

Do **not** use this skill for:

- Cross-compiling for other targets or tuning release profiles in general (see a cross-compilation/release-build skill); this skill only uses those outputs.
- Shrinking the binary itself beyond strip/profile basics (see a binary-size skill).
- Designing CI workflows (see a CI skill).

## Core Rules

1. **Multi-stage always.** Compile in a `rust` builder stage; copy only the final binary (and required runtime files) into the runtime stage.
2. **Cache dependencies separately from source.** Use the cargo-chef `planner -> builder -> runtime` pattern, or an equivalent manifest-only prebuild.
3. **Build locked.** Copy `Cargo.lock` and build with `--locked` so the image uses exactly the resolved versions.
4. **Pin base images.** Pin the Rust toolchain version (`rust:1.85-bookworm`), not `rust:latest`; pin by digest for high-assurance builds.
5. **Match libc and toolchain.** Build and runtime glibc versions must be compatible: a binary built on `bookworm` will not run on an older glibc base. For `scratch`, link statically (musl) with no dynamic dependencies.
6. **Run as non-root.** Set a numeric `USER` (for example `65532:65532`), which also works on `scratch` where no `/etc/passwd` exists.
7. **Provide trust roots.** TLS clients need CA certificates: use a distroless base (includes them), install `ca-certificates`, or use `webpki-roots`/bundled roots via rustls.
8. **Add `tzdata` only if needed.** Local-time or named-timezone handling needs zoneinfo; UTC-only services do not.
9. **Strip symbols.** `strip = true` (or `strip = "symbols"`) in `[profile.release]`, unless you ship separate debug symbols.
10. **Tight `.dockerignore`.** Exclude `target/`, `.git/`, docs, editor files, `.env` and secrets; keep files the build reads (`build.rs` inputs, migrations, templates).
11. **Verify.** Check image size, configured user, and that the binary starts, and report exact results.
12. **Never push or deploy** an image without explicit approval.

## Workflow

### Step 1: Start from a correct `.dockerignore`

Before:

```text
# (no .dockerignore: target/, .git/ and .env are sent to the daemon)
```

After:

```text
target/
**/target/
.git/
.github/
*.md
**/*.md
.env
.env.*
*.pem
*.key
Dockerfile*
.dockerignore
.idea/
.vscode/
```

- Keep anything read at build time: `build.rs` inputs, `migrations/` used by `sqlx::migrate!`, templates loaded with `include_str!`, and the README if `#![doc = include_str!("../README.md")]` is compiled in the image build. Un-ignore such files with `!README.md`.
- Excluding `.git/` is right unless a build script embeds the commit hash from git.

### Step 2: cargo-chef multi-stage build (glibc, distroless runtime)

Before (single stage, no caching of dependencies, toolchain shipped to production):

```dockerfile
FROM rust:latest
WORKDIR /app
COPY . .
RUN cargo build --release
CMD ["./target/release/acme-server"]
```

After:

```dockerfile
# syntax=docker/dockerfile:1
FROM rust:1.85-bookworm AS chef
RUN cargo install cargo-chef --locked --version ^0.1
WORKDIR /app

FROM chef AS planner
COPY . .
RUN cargo chef prepare --recipe-path recipe.json

FROM chef AS builder
COPY --from=planner /app/recipe.json recipe.json
# Builds only dependencies; cached until Cargo.toml/Cargo.lock/features change.
RUN cargo chef cook --release --locked --recipe-path recipe.json
COPY . .
RUN cargo build --release --locked --bin acme-server

FROM gcr.io/distroless/cc-debian12:nonroot AS runtime
COPY --from=builder /app/target/release/acme-server /usr/local/bin/acme-server
USER 65532:65532
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/acme-server"]
```

Why it works: `recipe.json` describes only the dependency graph (manifests, lockfile, features). `cargo chef cook` compiles dependencies into a layer keyed by that recipe, so editing `src/` reuses the cooked layer and rebuilds only the workspace crates.

Notes:

- Pin the cargo-chef version range or exact version for reproducible builds.
- Workspaces: run from the workspace root so all member manifests and the single `Cargo.lock` are in the recipe. Build one binary with `--bin` or `-p <package>`.
- Use `--locked` in both cook and build so lockfile drift fails the build instead of silently changing versions. If cook fails with `--locked` on an unusual setup, investigate the lockfile rather than dropping the flag.

### Step 3: Decide on BuildKit cache mounts

Alternative or complement: mount Cargo caches instead of relying on layers.

```dockerfile
# syntax=docker/dockerfile:1
FROM rust:1.85-bookworm AS builder
WORKDIR /app
COPY . .
RUN --mount=type=cache,target=/usr/local/cargo/registry \
    --mount=type=cache,target=/app/target \
    cargo build --release --locked --bin acme-server \
    && cp /app/target/release/acme-server /acme-server

FROM gcr.io/distroless/cc-debian12:nonroot
COPY --from=builder /acme-server /usr/local/bin/acme-server
USER 65532:65532
ENTRYPOINT ["/usr/local/bin/acme-server"]
```

| Aspect | cargo-chef layers | BuildKit cache mounts |
|--------|-------------------|-----------------------|
| Where cache lives | Image layer cache; exportable with registry/GHA cache (`--cache-to`) | Local builder cache only; not part of exported layer cache |
| Ephemeral CI runners | Works if layer cache is imported/exported | Cold unless the builder persists (cache mounts are not restored from remote cache) |
| Source-only change | Reuses cooked dependency layer | Incremental rebuild using cached target dir |
| Dockerfile complexity | Three stages | Simpler stages; must copy artifacts out of the mounted `target` |
| Concurrency | Safe | Concurrent builds sharing a cache dir can contend; add `sharing=locked` if needed |

Guidance: use cargo-chef when CI runners are ephemeral and you export cache to a registry. Cache mounts are good on persistent local or self-hosted builders. Combining both is possible, but cache-mounted `target` directories interact with cooked artifacts; test build times before adopting both.

### Step 4: Choose the runtime base

| Base | Use when | Approx. contents | Caveats |
|------|----------|------------------|---------|
| `gcr.io/distroless/cc-debian12:nonroot` | Dynamically linked glibc binary (default `x86_64-unknown-linux-gnu`) | glibc, libgcc, CA certs, tzdata, nonroot user | No shell, no package manager |
| `gcr.io/distroless/static-debian12:nonroot` | Statically linked binary (musl) needing CA certs/tzdata | CA certs, tzdata, nonroot user | No glibc |
| `scratch` | Fully static musl binary, smallest image | Nothing | No CA certs, no tzdata, no `/etc/passwd`; copy what you need; no shell for health checks |
| `debian:bookworm-slim` (or `ubuntu`) | Need a shell, glibc tooling, `apt` packages, debugging | Minimal Debian | Larger; install `ca-certificates` explicitly; create a non-root user |

Decision order:

1. Binary links glibc dynamically -> `distroless/cc-debian12:nonroot`.
2. Binary is static musl -> `distroless/static-debian12:nonroot`, or `scratch` if you bundle roots yourself and want the minimum.
3. Need OpenSSL dynamically, shell scripts, or OS tools -> `debian:bookworm-slim`, or prefer rustls to stay on distroless.
4. Need a shell only for debugging -> keep the minimal base and debug with an ephemeral debug container instead.

Static musl build for `scratch`:

```dockerfile
FROM rust:1.85-bookworm AS builder
RUN rustup target add x86_64-unknown-linux-musl && apt-get update && apt-get install -y --no-install-recommends musl-tools && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY . .
RUN cargo build --release --locked --target x86_64-unknown-linux-musl --bin acme-server

FROM scratch
COPY --from=builder /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/ca-certificates.crt
COPY --from=builder /app/target/x86_64-unknown-linux-musl/release/acme-server /acme-server
USER 65532:65532
ENTRYPOINT ["/acme-server"]
```

Check the binary is really static: `ldd <binary>` reports "not a dynamic executable" (or `file` reports "statically linked"). Crates that link C libraries may still pull in dynamic dependencies.

### Step 5: Non-root user

- Distroless `:nonroot` tags already run as UID 65532; set `USER 65532:65532` anyway so the intent is explicit and survives a base change.
- On `debian:bookworm-slim`, create a user or use a numeric UID:

```dockerfile
FROM debian:bookworm-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --system --uid 10001 --no-create-home --shell /usr/sbin/nologin app
COPY --from=builder /app/target/release/acme-server /usr/local/bin/acme-server
USER 10001:10001
ENTRYPOINT ["/usr/local/bin/acme-server"]
```

- Non-root cannot bind ports below 1024. Listen on 8080/3000 and map ports outside the container.
- Any directory the process writes to (data, cache, SQLite files) must be owned by that UID; set ownership in the image or via the volume.

### Step 6: CA certificates and tzdata

- `native-tls`/OpenSSL and rustls with platform roots (`rustls-native-certs`) read the system trust store. Distroless includes CA certs; `scratch` and plain `debian-slim` may not.
- rustls with `webpki-roots` bundles Mozilla roots into the binary and needs no system files; good for `scratch`.
- For `scratch`, copy `/etc/ssl/certs/ca-certificates.crt` from the builder if the binary uses system roots.
- Timezones: chrono-tz bundles its own data; `chrono::Local`, `time` local offsets, and C libraries read `/usr/share/zoneinfo` and `TZ`. If the app formats local times or uses named zones through the OS, ensure tzdata is present (distroless has it; on slim install `tzdata`; on `scratch` copy `/usr/share/zoneinfo`).

### Step 7: Strip and size the binary

```toml
[profile.release]
strip = true        # remove symbol tables
lto = "thin"        # smaller, often faster; slower builds
codegen-units = 1   # better optimization; slower builds
panic = "abort"     # smaller; no unwinding, catch_unwind will not work
```

Apply only the options that fit the service: `panic = "abort"` changes panic behaviour, so do not enable it if the app relies on unwinding or catching panics.

### Step 8: Verify

```sh
docker build -t acme-server:test .
docker image inspect acme-server:test --format '{{.Size}} bytes, user={{.Config.User}}'
docker run --rm --entrypoint /usr/local/bin/acme-server acme-server:test --version   # if supported
docker run -d --name acme-test -p 8080:8080 acme-server:test
docker logs acme-test
```

- Rebuild after a `src/`-only change and confirm the dependency step is `CACHED`.
- Confirm the user is non-root and numeric.
- Health checks: `scratch`/distroless have no shell or curl. Use a binary subcommand (`acme-server healthcheck`), a Kubernetes probe, or an orchestrator-level check.
- Report each check as Passed / Failed / Not run. If Docker is unavailable, say `Not run`.

Details: [Dockerfile patterns](references/dockerfile-patterns.md) and [Runtime base and verification checklist](references/runtime-base-and-verification.md).

## Common Anti-Patterns

| Anti-pattern | Why it hurts | Do instead |
|--------------|--------------|------------|
| Single-stage image based on `rust` | Ships compiler and sources; GB-sized image, large attack surface | Multi-stage; copy only the binary to runtime |
| `COPY . .` before building dependencies | Any source change recompiles every dependency | cargo-chef recipe, or copy manifests first and prebuild deps |
| No `.dockerignore` | `target/` and `.git/` inflate context; secrets can leak into layers | Tight ignore list; keep build inputs |
| Copying secrets into build layers | Layers retain deleted files | BuildKit secret mounts (`--mount=type=secret`), never `ENV`/`ARG` for secrets |
| Running as root | Larger blast radius if compromised | Numeric non-root `USER` |
| `scratch` with a glibc dynamic binary | "no such file or directory" at start (missing loader) | distroless `cc`, or static musl |
| Builder on newer Debian than runtime | `GLIBC_2.xx not found` | Same or older glibc in builder than runtime |
| `scratch` + system-root TLS | TLS fails: no CA bundle | Copy CA bundle or use `webpki-roots` |
| `rust:latest` | Builds change under you | Pin toolchain version |
| Relying on cache mounts in ephemeral CI | Cache lost every run | cargo-chef + exported layer cache |
| Shell-form `ENTRYPOINT` | Shell becomes PID 1; signals not forwarded | Exec form `ENTRYPOINT ["/path/bin"]` |

## Stop Rules

Stop and ask the user when:

- The next step is `docker push`, publishing to a registry, or deploying, without explicit approval.
- The build would need registry credentials, private crate access, or secrets.
- Choosing a runtime base requires knowing deployment constraints (orchestrator policies, required OS tools) that are not given.
- Switching to `panic = "abort"`, musl, or a different libc could change runtime behaviour and the trade-off has not been accepted.
- Docker is unavailable: report build/size/run checks as `Not run`; do not claim the image works.

## References

- [Dockerfile patterns](references/dockerfile-patterns.md)
- [Runtime base and verification checklist](references/runtime-base-and-verification.md)
