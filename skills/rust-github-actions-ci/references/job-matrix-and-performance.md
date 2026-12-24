# Job Matrix and Performance

Layout, caching, and matrix guidance for Rust CI.

## Recommended job layout

| Job | Command | Toolchain | Why separate |
| --- | --- | --- | --- |
| fmt | `cargo fmt --all -- --check` | stable + rustfmt | Seconds; fails fast on style |
| clippy | `cargo clippy --locked --all-targets --all-features -- -D warnings` | stable + clippy | Lint gate |
| test | `cargo test --locked --all-features` | stable (optionally OS matrix) | Behaviour gate |
| doc | `RUSTDOCFLAGS="-D warnings" cargo doc --locked --no-deps --all-features` | stable | Docs/link gate |
| msrv | `cargo check --locked --all-targets` | `rust-version` | Compatibility gate |
| features | `cargo hack check --feature-powerset` or curated list | stable | Feature combination gate |

## Caching

```yaml
- uses: dtolnay/rust-toolchain@stable
- uses: Swatinem/rust-cache@v2
  with:
    shared-key: clippy
```

- Install the toolchain before the cache step so the cache key includes the compiler version.
- Jobs that compile with different flags (clippy vs test vs different features) produce different artefacts; a `shared-key` per job type avoids restoring mismatched caches.
- `Swatinem/rust-cache` removes non-reusable incremental artefacts and workspace crates from the cache by default.
- Cache does not replace `--locked`; it only speeds compilation.

## Faster builds

- Set `CARGO_TERM_COLOR=always`.
- Use `--locked` everywhere for reproducibility.
- Prefer `cargo check` for MSRV/feature gates when running tests is unnecessary.
- Consider `[profile.dev] debug = "line-tables-only"` or `debug = false` to cut link time, if debugging CI failures does not need full debug info.
- Use `cargo nextest run` for faster, better-isolated test execution (doctests still need `cargo test --doc`).

## Feature matrix sizing

| Feature count | Strategy |
| --- | --- |
| 0–4 optional features | `--feature-powerset` |
| 5–8 | `--feature-powerset --depth 2` plus `--all-features` |
| 9+ | Curated list: none, each alone, default, all |

Always include `--no-default-features` in some form; default features can hide missing imports behind optional deps.

## MSRV strategies

- Single source of truth: `rust-version` in `Cargo.toml`. Extract it in CI if you want to avoid duplication:

```yaml
      - id: msrv
        run: echo "version=$(cargo metadata --no-deps --format-version 1 | jq -r '.packages[0].rust_version')" >> "$GITHUB_OUTPUT"
      - uses: dtolnay/rust-toolchain@master
        with:
          toolchain: ${{ steps.msrv.outputs.version }}
```

- In a workspace, read the member's `rust_version` or the workspace-inherited value.
- Run `cargo check`, not clippy, on MSRV.

## Concurrency

```yaml
concurrency:
  group: ${{ github.workflow }}-${{ github.event.pull_request.number || github.sha }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}
```

- Cancel superseded PR runs.
- Do not cancel runs on `main` pushes if each commit's result matters; keying by `github.sha` keeps them separate.

## OS matrix notes

- `windows-latest`: path separators and line endings; ensure `.gitattributes` keeps LF for sources if rustfmt checks line endings.
- `macos-latest`: runner architecture may be arm64; check target assumptions.
- Use `fail-fast: false`.

## Performance and correctness checklist

- [ ] Independent checks run as parallel jobs.
- [ ] Cache step follows toolchain step.
- [ ] `--locked` used in build/test/check commands.
- [ ] Clippy covers `--all-targets`.
- [ ] Doc job denies warnings.
- [ ] MSRV job uses declared `rust-version`.
- [ ] Feature matrix covers no-default and all-features.
- [ ] Concurrency cancels outdated PR runs.
- [ ] Required check names are stable (aggregator job if needed).
