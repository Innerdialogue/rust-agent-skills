# Dockerfile Patterns

## 1. cargo-chef workspace layout

Workspace with `crates/acme-server` (binary) and `crates/acme-core` (library):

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
RUN cargo chef cook --release --locked --recipe-path recipe.json
COPY . .
RUN cargo build --release --locked -p acme-server --bin acme-server

FROM gcr.io/distroless/cc-debian12:nonroot
COPY --from=builder /app/target/release/acme-server /usr/local/bin/acme-server
USER 65532:65532
ENTRYPOINT ["/usr/local/bin/acme-server"]
```

The planner must see every member manifest, so copy the whole workspace (filtered by `.dockerignore`).

## 2. cargo-chef without installing it each build

Use the upstream cargo-chef image to skip `cargo install`:

```dockerfile
FROM lukemathwalker/cargo-chef:latest-rust-1.85-bookworm AS chef
WORKDIR /app
```

Pin the tag (and digest for strict reproducibility). Installing with `cargo install cargo-chef --locked` inside a pinned `rust` image is the alternative when you want one fewer third-party image.

## 3. Manifest-only prebuild (no cargo-chef)

Works for a single crate without extra tools:

```dockerfile
FROM rust:1.85-bookworm AS builder
WORKDIR /app
COPY Cargo.toml Cargo.lock ./
RUN mkdir src && echo 'fn main() {}' > src/main.rs \
 && cargo build --release --locked \
 && rm -rf src
COPY . .
RUN touch src/main.rs && cargo build --release --locked --bin acme-server
```

Caveats: fragile with workspaces, multiple binaries, `build.rs`, or libraries; `touch` is needed so Cargo notices the real sources are newer than the dummy build. Prefer cargo-chef for anything beyond one binary crate.

## 4. Build-time secrets (private registries)

```dockerfile
RUN --mount=type=secret,id=cargo_token \
    CARGO_REGISTRIES_PRIVATE_TOKEN="$(cat /run/secrets/cargo_token)" \
    cargo chef cook --release --locked --recipe-path recipe.json
```

```sh
docker build --secret id=cargo_token,env=CARGO_TOKEN -t acme-server .
```

Secret mounts are not stored in layers. `ARG`/`ENV` values and copied credential files persist in image history.

## 5. SQLx offline mode and build inputs

If the build uses `sqlx::query!` macros against a live database, enable offline mode and ship the prepared data:

```dockerfile
ENV SQLX_OFFLINE=true
```

Keep `.sqlx/` and `migrations/` out of `.dockerignore`. The same applies to any file read by `include_str!`, `include_bytes!`, or `build.rs`.

## 6. CI cache export (ephemeral runners)

```sh
docker buildx build \
  --cache-from type=registry,ref=registry.example.com/acme-server:buildcache \
  --cache-to type=registry,ref=registry.example.com/acme-server:buildcache,mode=max \
  -t acme-server:ci .
```

`mode=max` exports intermediate stage layers (planner/builder), which is what makes cargo-chef effective across CI runs. BuildKit cache mounts are not included in this exported cache.

## 7. Layer and rebuild diagnosis

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| Dependencies rebuild on every source edit | No recipe/manifest split, or `.dockerignore` missing so context changes constantly | cargo-chef; ignore `target/` |
| `cargo chef cook` re-runs although manifests unchanged | Lockfile or feature flags changed; base image tag moved | Expected if inputs changed; pin base |
| Build context upload slow | Large `target/`, assets, `.git/` sent | Tighten `.dockerignore` |
| Binary missing in runtime stage | Copied from wrong path (`--target` output dir, workspace dir) | Check `target/release` vs `target/<triple>/release` |
