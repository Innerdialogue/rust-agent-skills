# rust-agent-skills

[![CI](https://github.com/Innerdialogue/rust-agent-skills/actions/workflows/ci.yml/badge.svg)](https://github.com/Innerdialogue/rust-agent-skills/actions/workflows/ci.yml)

A central hub of 100+ portable AI agent skills for Rust and Cargo work (105 skills across 11 categories), with a router skill (`using-rust-agent-skills`) that picks the right skill for a task, and one-command installers that copy any or all of the skills into the skills directory of Cursor, Claude Code, Codex, or any other path.

The collection contains the 12 flagship skills, each of which also has its own standalone repository with executable Cargo fixtures; the `using-rust-agent-skills` router; and 92 focused domain skills covering ownership and types, crates and workspaces, async and concurrency, performance, testing, web services and databases, CLI and systems, unsafe Rust and security, macros, tooling, and CI/CD, and data, time, text, caching, and workflows.

## Quick install

Clone this repository, then from its root:

```sh
# List all available skills (105)
sh scripts/install.sh --list

# Install all skills for Cursor (~/.cursor/skills, the default target)
sh scripts/install.sh --all

# Install selected skills for Claude Code (~/.claude/skills)
sh scripts/install.sh --target claude rust-systematic-debugging rust-tdd

# Install all skills for Codex (~/.codex/skills)
sh scripts/install.sh --all --target codex

# Install into any directory, or preview without writing anything
sh scripts/install.sh --all --target ./my-skills
sh scripts/install.sh --all --target cursor --dry-run
```

On Windows (PowerShell):

```powershell
powershell -ExecutionPolicy Bypass -File scripts/install.ps1 -List
powershell -ExecutionPolicy Bypass -File scripts/install.ps1 -All
powershell -ExecutionPolicy Bypass -File scripts/install.ps1 -Target claude -Skills rust-systematic-debugging,rust-tdd
```

Each skill is copied as `skills/<name>/` into `<target>/<name>/`, keeping its `SKILL.md` and `references/` together. If `<target>/<name>/` already exists, it is replaced with the version from this repository. Skills can be named in full (`rust-systematic-debugging`), by short alias (`systematic-debugging`), or as `rust-tdd` for `rust-test-driven-development`. Unknown names and names containing path separators or `..` are refused. Run `sh scripts/install.sh --help` or `install.ps1 -Help` for all options.

You can also copy a `skills/<name>/` folder by hand into your agent's skills directory.

## Skills

The 105 skills (100+) are grouped into 11 categories: categories 1-10 contain 10 skills each, and category 11 contains 5 bonus skills. Start with [`using-rust-agent-skills`](skills/using-rust-agent-skills/SKILL.md) if you are not sure which skill fits a task. **Flagship** marks the 12 flagship skills that also have a standalone repository with executable Cargo fixtures.

### 1. Core Engineering & Workflow

| Skill | What it does | Licence | Standalone repo |
| --- | --- | --- | --- |
| [`using-rust-agent-skills`](skills/using-rust-agent-skills/SKILL.md) | Route a Rust task to the right skill in this collection and load only the 1-2 skills the task needs. | MIT | — |
| [`rust-systematic-debugging`](skills/rust-systematic-debugging/SKILL.md) | Reproduce, isolate, and diagnose runtime misbehaviour (panics, failing or flaky tests, logic regressions, async hangs, suspected UB) with evidence before proposing a fix. | MIT | [rust-systematic-debugging](https://github.com/Innerdialogue/rust-systematic-debugging) (flagship) |
| [`rust-test-driven-development`](skills/rust-test-driven-development/SKILL.md) | Drive feature work and bug fixes with strict Red-Green-Refactor in Cargo, confirming each new test fails for the right reason before implementing. | MIT | [rust-test-driven-development](https://github.com/Innerdialogue/rust-test-driven-development) (flagship) |
| [`rust-safe-refactor`](skills/rust-safe-refactor/SKILL.md) | Restructure crates or workspaces in small, reversible, Cargo-verified steps while preserving public APIs, auto-traits, drop order, error contracts, and behaviour. | Apache-2.0 (+ `NOTICE`) | [rust-safe-refactor](https://github.com/Innerdialogue/rust-safe-refactor) (flagship) |
| [`rust-code-simplification`](skills/rust-code-simplification/SKILL.md) | Simplify working Rust code for clarity without changing behaviour: flatter control flow, readable iterators, fewer redundant clones and allocations. | MIT | [rust-code-simplification](https://github.com/Innerdialogue/rust-code-simplification) (flagship) |
| [`rust-constraint-gates`](skills/rust-constraint-gates/SKILL.md) | Turn prose rules and recurring review findings into machine-enforced gates (lints, type-system invariants, crate boundaries, architecture tests) and ratchet them onto existing crates. | MIT | [rust-constraint-gates](https://github.com/Innerdialogue/rust-constraint-gates) (flagship) |
| [`rust-receiving-code-review`](skills/rust-receiving-code-review/SKILL.md) | Classify review feedback, verify each claim with Cargo tools, check Rust regression traps, push back with evidence, and apply valid fixes one at a time. | MIT | [rust-receiving-code-review](https://github.com/Innerdialogue/rust-receiving-code-review) (flagship) |
| [`rust-verification-before-completion`](skills/rust-verification-before-completion/SKILL.md) | Before claiming work is done, run fresh Cargo gates (tests, doc-tests, lints, formatting, docs, feature flags) and report each as Passed, Failed, or Not run. | MIT | [rust-verification-before-completion](https://github.com/Innerdialogue/rust-verification-before-completion) (flagship) |
| [`rust-finishing-a-branch`](skills/rust-finishing-a-branch/SKILL.md) | Run a fresh pre-handoff Cargo gate, audit the diff for Cargo and Git hygiene, and present merge, PR, keep, or discard options without force-pushing. | MIT | [rust-finishing-a-branch](https://github.com/Innerdialogue/rust-finishing-a-branch) (flagship) |
| [`rust-dependency-upgrade`](skills/rust-dependency-upgrade/SKILL.md) | Plan and verify safe incremental dependency upgrades: inventory, risk triage, one breaking family at a time, fresh Cargo gates, and rollback rules. | MIT | [rust-dependency-upgrade](https://github.com/Innerdialogue/rust-dependency-upgrade) (flagship) |

### 2. Ownership, Types & Compiler Mastery

| Skill | What it does | Licence | Standalone repo |
| --- | --- | --- | --- |
| [`rust-borrow-checker-fixes`](skills/rust-borrow-checker-fixes/SKILL.md) | Diagnose and fix borrow-checker and ownership errors (E0382, E0499, E0502, E0505, E0506, E0507, E0597) by restructuring ownership instead of fighting the compiler. | MIT | — |
| [`rust-lifetime-elision-and-bounds`](skills/rust-lifetime-elision-and-bounds/SKILL.md) | Apply the lifetime elision rules, add explicit lifetimes when needed (E0106), and reason about higher-ranked bounds, variance, and 'static. | MIT | — |
| [`rust-trait-design-and-coherence`](skills/rust-trait-design-and-coherence/SKILL.md) | Design traits and implementations that respect the orphan rule and coherence (E0117, E0119), including sealed and extension traits and dyn compatibility. | MIT | — |
| [`rust-typestate-and-newtypes`](skills/rust-typestate-and-newtypes/SKILL.md) | Encode invariants in the type system with typestate machines, validated newtypes, units, and PhantomData. | MIT | — |
| [`rust-error-handling-design`](skills/rust-error-handling-design/SKILL.md) | Design error types: thiserror-style enums for libraries versus anyhow-style errors for applications, with sources, context, and ? conversions. | MIT | — |
| [`rust-generics-and-associated-types`](skills/rust-generics-and-associated-types/SKILL.md) | Choose generic type parameters versus associated types, use GATs, and pick impl Trait versus dyn Trait for arguments and returns. | MIT | — |
| [`rust-enums-and-pattern-matching`](skills/rust-enums-and-pattern-matching/SKILL.md) | Model state and data with enums and match them exhaustively, choosing match versus Option/Result combinators and let ... else. | MIT | — |
| [`rust-interior-mutability`](skills/rust-interior-mutability/SKILL.md) | Choose and use Cell, RefCell, OnceLock, Mutex, RwLock, and atomics correctly, avoiding runtime borrow panics and locks held across .await. | MIT | — |
| [`rust-smart-pointers-and-cow`](skills/rust-smart-pointers-and-cow/SKILL.md) | Choose Box, Rc, Arc, Weak, and Cow deliberately, and avoid reference cycles and needless heap indirection. | MIT | — |
| [`rust-pin-and-unpin`](skills/rust-pin-and-unpin/SKILL.md) | Work with Pin and Unpin correctly: structural pinning, Box::pin versus pin!, projections, and self-referential futures. | MIT | — |

### 3. Architecture, Crates & Workspaces

| Skill | What it does | Licence | Standalone repo |
| --- | --- | --- | --- |
| [`rust-codebase-architecture`](skills/rust-codebase-architecture/SKILL.md) | Audit a crate or workspace for shallow or leaky module and crate seams, produce an HTML deepening report, and refactor a chosen candidate while preserving behaviour. | MIT | [rust-codebase-architecture](https://github.com/Innerdialogue/rust-codebase-architecture) (flagship) |
| [`rust-workspace-layout`](skills/rust-workspace-layout/SKILL.md) | Create, restructure, or review multi-crate Cargo workspaces: virtual versus root-package manifests, workspace dependency and package inheritance, and crate splitting. | MIT | — |
| [`rust-feature-flags-and-additive-features`](skills/rust-feature-flags-and-additive-features/SKILL.md) | Add, rename, or review Cargo features so they stay strictly additive, using dep: optional dependencies and feature forwarding, and test the feature matrix. | MIT | — |
| [`rust-public-api-design`](skills/rust-public-api-design/SKILL.md) | Design or review a library's public API: flexible parameter and return types, builders, #[must_use], #[non_exhaustive], and sealed traits. | MIT | — |
| [`rust-semver-and-breaking-changes`](skills/rust-semver-and-breaking-changes/SKILL.md) | Decide whether a library change is breaking under Cargo's SemVer rules and plan version bumps and releases. | MIT | — |
| [`rust-deprecation-migration`](skills/rust-deprecation-migration/SKILL.md) | Deprecate and migrate public APIs without silent semver breaks, using `#[deprecated]` notes, delegating shims, parity tests, and planned removal. | MIT | [rust-deprecation-migration](https://github.com/Innerdialogue/rust-deprecation-migration) (flagship) |
| [`rust-msrv-management`](skills/rust-msrv-management/SKILL.md) | Set, enforce, and bump a crate's minimum supported Rust version (MSRV) with rust-version, the MSRV-aware resolver, and CI checks. | MIT | — |
| [`rust-crate-publishing-checklist`](skills/rust-crate-publishing-checklist/SKILL.md) | Prepare and verify a crate before publishing to crates.io: manifest metadata, packaged contents, docs.rs builds, examples, and yanking. | MIT | — |
| [`rust-module-visibility-and-reexports`](skills/rust-module-visibility-and-reexports/SKILL.md) | Control module visibility (pub, pub(crate), pub(super)) and design a clean crate facade with pub use re-exports. | MIT | — |
| [`rust-zero-dependency-design`](skills/rust-zero-dependency-design/SKILL.md) | Decide when std, core, or alloc beats adding a crate, replace micro-crates with standard APIs, and keep dependency trees small. | MIT | — |

### 4. Async, Tokio & Concurrency

| Skill | What it does | Licence | Standalone repo |
| --- | --- | --- | --- |
| [`rust-async-architecture`](skills/rust-async-architecture/SKILL.md) | Decide between async Rust and OS threads, structure async/sync boundaries, and design runtime-agnostic crates. | MIT | — |
| [`rust-tokio-runtime-and-tasks`](skills/rust-tokio-runtime-and-tasks/SKILL.md) | Spawn and supervise Tokio tasks with JoinSet or structured concurrency, handle Send + 'static bounds, and choose runtime flavours. | MIT | — |
| [`rust-async-cancellation-safety`](skills/rust-async-cancellation-safety/SKILL.md) | Write or review tokio::select! loops, timeouts, and cancellable workflows so dropped futures do not lose data or break invariants. | MIT | — |
| [`rust-channels-and-backpressure`](skills/rust-channels-and-backpressure/SKILL.md) | Choose async channels (mpsc, oneshot, broadcast, watch), bound them to prevent unbounded growth, and design backpressure and drop semantics. | MIT | — |
| [`rust-deadlock-and-lock-contention`](skills/rust-deadlock-and-lock-contention/SKILL.md) | Fix or prevent deadlocks and lock contention, avoid Mutex guards held across .await, choose std versus tokio locks, and diagnose hung tasks. | MIT | — |
| [`rust-graceful-shutdown`](skills/rust-graceful-shutdown/SKILL.md) | Implement graceful shutdown in async services: SIGINT/SIGTERM, cancellation signals, draining tasks with timeouts, and flush and drop order. | MIT | — |
| [`rust-streams-and-backpressure`](skills/rust-streams-and-backpressure/SKILL.md) | Work with futures::Stream and tokio_stream: bound concurrency with buffered or buffer_unordered and avoid unbounded collect memory spikes. | MIT | — |
| [`rust-blocking-in-async`](skills/rust-blocking-in-async/SKILL.md) | Find and fix blocking code inside async tasks with spawn_blocking, rayon handoff, and blocking budgets. | MIT | — |
| [`rust-rayon-data-parallelism`](skills/rust-rayon-data-parallelism/SKILL.md) | Parallelise CPU-bound workloads with rayon, avoid false sharing and oversubscription, and bridge rayon with Tokio. | MIT | — |
| [`rust-atomics-and-memory-ordering`](skills/rust-atomics-and-memory-ordering/SKILL.md) | Write or review lock-free atomics, choose memory orderings, implement CAS loops, and decide when a Mutex is simpler and safer. | MIT | — |

### 5. Performance, Memory & Profiling

| Skill | What it does | Licence | Standalone repo |
| --- | --- | --- | --- |
| [`rust-performance-optimization`](skills/rust-performance-optimization/SKILL.md) | Optimise measure-first in `--release` builds, using deterministic work metrics and keeping a change only when correctness holds and measured work drops. | MIT | [rust-performance-optimization](https://github.com/Innerdialogue/rust-performance-optimization) (flagship) |
| [`rust-allocation-reduction`](skills/rust-allocation-reduction/SKILL.md) | Remove avoidable heap allocations from hot paths with capacity reservation, buffer reuse, Cow, and the entry API. | MIT | — |
| [`rust-criterion-benchmarking`](skills/rust-criterion-benchmarking/SKILL.md) | Write trustworthy criterion microbenchmarks, avoid optimised-away workloads, and compare versions or implementations. | MIT | — |
| [`rust-flamegraph-and-cpu-profiling`](skills/rust-flamegraph-and-cpu-profiling/SKILL.md) | Profile Rust programs measure-first with cargo-flamegraph, perf, samply, and dhat heap profiling, and read the results. | MIT | — |
| [`rust-zero-copy-parsing`](skills/rust-zero-copy-parsing/SKILL.md) | Parse and pass data by borrowing slices instead of copying, using serde borrow, Cow, and bytes::Bytes. | MIT | — |
| [`rust-iterators-and-collect-costs`](skills/rust-iterators-and-collect-costs/SKILL.md) | Cut iterator and collect costs: avoid intermediate collections, preserve size hints, and reuse buffers. | MIT | — |
| [`rust-binary-size-reduction`](skills/rust-binary-size-reduction/SKILL.md) | Shrink release binaries and WASM modules with measured profile changes, bloat audits, monomorphization outlining, and feature trimming. | MIT | — |
| [`rust-compile-time-optimization`](skills/rust-compile-time-optimization/SKILL.md) | Diagnose and reduce slow builds and rebuilds using timings, llvm-lines, faster linkers, and workspace and generics hygiene. | MIT | — |
| [`rust-simd-and-autovectorization`](skills/rust-simd-and-autovectorization/SKILL.md) | Speed up numeric and byte loops by helping LLVM auto-vectorize, and decide when explicit SIMD is justified. | MIT | — |
| [`rust-cache-friendly-data-layout`](skills/rust-cache-friendly-data-layout/SKILL.md) | Lay out data so hot loops touch fewer cache lines, using compact structs, struct-of-arrays, and arenas. | MIT | — |

### 6. Testing, Fuzzing & Reliability

| Skill | What it does | Licence | Standalone repo |
| --- | --- | --- | --- |
| [`rust-property-based-testing`](skills/rust-property-based-testing/SKILL.md) | Write invariant-based property tests with proptest, build strategies, shrink failures, and commit regression seeds. | MIT | — |
| [`rust-fuzz-testing`](skills/rust-fuzz-testing/SKILL.md) | Write and run coverage-guided fuzz targets with cargo-fuzz and arbitrary, manage corpora, and triage crashes. | MIT | — |
| [`rust-miri-ub-checking`](skills/rust-miri-ub-checking/SKILL.md) | Run Miri on unsafe code to detect undefined behaviour such as aliasing violations, uninitialised reads, and provenance errors. | MIT | — |
| [`rust-snapshot-testing`](skills/rust-snapshot-testing/SKILL.md) | Write reviewable snapshot tests with insta, redact non-deterministic fields, and review snapshots in CI. | MIT | — |
| [`rust-mocking-and-test-doubles`](skills/rust-mocking-and-test-doubles/SKILL.md) | Design testable boundaries with in-memory fakes, thin traits, and dependency injection, including fault injection. | MIT | — |
| [`rust-async-testing`](skills/rust-async-testing/SKILL.md) | Write fast, deterministic async tests with Tokio paused time, timeouts, and explicit cancellation checks. | MIT | — |
| [`rust-doctest-and-examples`](skills/rust-doctest-and-examples/SKILL.md) | Write runnable doc-tests and Cargo examples that stay accurate in CI, with honest no_run, compile_fail, and hidden setup. | MIT | — |
| [`rust-compile-fail-tests`](skills/rust-compile-fail-tests/SKILL.md) | Verify negative type-system guarantees with trybuild UI tests and compile_fail doc-tests. | MIT | — |
| [`rust-mutation-testing`](skills/rust-mutation-testing/SKILL.md) | Use cargo-mutants to measure test effectiveness and triage surviving mutants. | MIT | — |
| [`rust-flaky-test-elimination`](skills/rust-flaky-test-elimination/SKILL.md) | Diagnose and eliminate flaky tests caused by shared state, env races, ports, temp directories, timing, or iteration order. | MIT | — |

### 7. Web Services, APIs & Databases

| Skill | What it does | Licence | Standalone repo |
| --- | --- | --- | --- |
| [`rust-axum-service-design`](skills/rust-axum-service-design/SKILL.md) | Design and refactor Axum services: router composition, shared state, typed extractors, error responses, Tower layers, and handler tests. | MIT | — |
| [`rust-http-client-resilience`](skills/rust-http-client-resilience/SKILL.md) | Build resilient reqwest HTTP clients with connection pools, timeouts, bounded retries with backoff, and streaming limits. | MIT | — |
| [`rust-serde-serialization-patterns`](skills/rust-serde-serialization-patterns/SKILL.md) | Serialise and deserialise with serde: enum tagging, wire versioning, custom implementations, and JSON pitfalls. | MIT | — |
| [`rust-sqlx-queries-and-migrations`](skills/rust-sqlx-queries-and-migrations/SKILL.md) | Write and migrate sqlx queries: pool sizing, transactions, compile-time checked queries, and offline mode. | MIT | — |
| [`rust-auth-and-session-security`](skills/rust-auth-and-session-security/SKILL.md) | Implement authentication, password hashing, JWT validation, session cookies, and RBAC guards securely. | MIT | — |
| [`rust-input-validation-at-boundaries`](skills/rust-input-validation-at-boundaries/SKILL.md) | Enforce parse-don't-validate at HTTP, CLI, and message boundaries with validated newtypes, size limits, and structured errors. | MIT | — |
| [`rust-structured-logging-and-tracing`](skills/rust-structured-logging-and-tracing/SKILL.md) | Set up structured logging with tracing: subscribers, EnvFilter, spans across async tasks, and PII redaction. | MIT | — |
| [`rust-opentelemetry-instrumentation`](skills/rust-opentelemetry-instrumentation/SKILL.md) | Wire OpenTelemetry tracing and metrics with OTLP export, context propagation, low-cardinality labels, and sampling. | MIT | — |
| [`rust-graphql-and-grpc-services`](skills/rust-graphql-and-grpc-services/SKILL.md) | Build tonic gRPC and async-graphql APIs with deadlines, error mapping, streaming backpressure, and DataLoaders. | MIT | — |
| [`rust-rate-limiting-and-middleware`](skills/rust-rate-limiting-and-middleware/SKILL.md) | Configure Tower middleware with correct ordering, per-key rate limiting, concurrency limits, timeouts, and load shedding. | MIT | — |

### 8. CLI, Systems, IO & Networking

| Skill | What it does | Licence | Standalone repo |
| --- | --- | --- | --- |
| [`rust-clap-cli-design`](skills/rust-clap-cli-design/SKILL.md) | Design or refactor clap CLIs with derive (Parser, Subcommand, ValueEnum): flag/env precedence, shell completions, and separating parsing from testable library logic. | MIT | — |
| [`rust-filesystem-and-path-safety`](skills/rust-filesystem-and-path-safety/SKILL.md) | Handle Path/PathBuf safely: prevent path traversal and symlink escapes, write files atomically, handle non-UTF-8 paths, and avoid filesystem TOCTOU races. | MIT | — |
| [`rust-buffered-io-and-streaming`](skills/rust-buffered-io-and-streaming/SKILL.md) | Optimise or fix buffered I/O (BufReader, BufWriter), flush safely before drop, reuse line buffers, and stream large files without running out of memory. | MIT | — |
| [`rust-process-and-signal-handling`](skills/rust-process-and-signal-handling/SKILL.md) | Spawn subprocesses safely with std or tokio Command: avoid shell injection and pipe deadlocks, enforce timeouts and kill_on_drop, and handle OS signals. | MIT | — |
| [`rust-config-and-env-loading`](skills/rust-config-and-env-loading/SKILL.md) | Load layered configuration (defaults, file, env, CLI flags) with strict serde deserialisation, startup validation, and secrets kept out of files and logs. | MIT | — |
| [`rust-tcp-udp-and-tls-networking`](skills/rust-tcp-udp-and-tls-networking/SKILL.md) | Write TCP, UDP, and rustls TLS networking code with message framing, partial read/write handling, timeouts, and safe certificate verification. | MIT | — |
| [`rust-cross-platform-portability`](skills/rust-cross-platform-portability/SKILL.md) | Write or audit portable Rust across Linux, macOS, and Windows: path separators, line endings, case sensitivity, and clean cfg(unix)/cfg(windows) isolation. | MIT | — |
| [`rust-terminal-ux-and-exit-codes`](skills/rust-terminal-ux-and-exit-codes/SKILL.md) | Design CLI terminal output: separate stdout data from stderr diagnostics, detect TTYs, respect NO_COLOR, support --json, and return conventional exit codes. | MIT | — |
| [`rust-parser-combinators`](skills/rust-parser-combinators/SKILL.md) | Write zero-copy parsers with winnow or nom, produce contextual parse errors, avoid exponential backtracking, and enforce nesting and input size limits. | MIT | — |
| [`rust-embedded-and-no-std`](skills/rust-embedded-and-no-std/SKILL.md) | Write or port no_std and embedded crates: core versus alloc, fixed-capacity collections such as heapless, panic-free paths, and an additive std feature. | MIT | — |

### 9. Unsafe Rust, FFI & Security Auditing

| Skill | What it does | Licence | Standalone repo |
| --- | --- | --- | --- |
| [`rust-unsafe-soundness-audit`](skills/rust-unsafe-soundness-audit/SKILL.md) | Audit unsafe code for undefined behaviour (aliasing, provenance, alignment, validity, MaybeUninit, Send/Sync, FFI), wrap it in sound safe APIs, and check with Miri. | MIT | — |
| [`rust-safety-comments-and-invariants`](skills/rust-safety-comments-and-invariants/SKILL.md) | Write or review # Safety docs, // SAFETY comments, and safety invariants, and enable Clippy lints for undocumented unsafe code. | MIT | — |
| [`rust-c-ffi-bindgen-and-abi`](skills/rust-c-ffi-bindgen-and-abi/SKILL.md) | Write or review Rust/C boundaries: extern C, repr(C), C strings, opaque handles, null checks, panic containment, and bindgen or cbindgen setup. | MIT | — |
| [`rust-python-pyo3-bindings`](skills/rust-python-pyo3-bindings/SKILL.md) | Build Python extension modules with PyO3: pyclass and pyfunction APIs, GIL handling, mapping errors to Python exceptions, and packaging wheels with maturin. | MIT | — |
| [`rust-wasm-and-wasm-bindgen`](skills/rust-wasm-and-wasm-bindgen/SKILL.md) | Compile Rust to WebAssembly with wasm-bindgen: JS boundary costs, unsupported std APIs on wasm32, and shrinking .wasm size. | MIT | — |
| [`rust-supply-chain-and-cargo-audit`](skills/rust-supply-chain-and-cargo-audit/SKILL.md) | Audit dependencies for vulnerabilities, yanked or unmaintained crates, licence issues, duplicates, and untrusted sources with cargo-audit and cargo-deny. | MIT | — |
| [`rust-secrets-and-zeroize`](skills/rust-secrets-and-zeroize/SKILL.md) | Handle keys, tokens, and passwords safely: secret wrappers, zeroize on drop, redacted Debug output, no secrets in logs, and constant-time comparison. | MIT | — |
| [`rust-integer-overflow-and-panic-freedom`](skills/rust-integer-overflow-and-panic-freedom/SKILL.md) | Prevent panics, wrapping, and truncation on critical paths: overflow checks, bounds and UTF-8 boundary checks, safe casts, and panic-freedom lints. | MIT | — |
| [`rust-dos-and-unbounded-input-defense`](skills/rust-dos-and-unbounded-input-defense/SKILL.md) | Defend parsers, decoders, and servers against resource exhaustion from untrusted input: decompression bombs, length prefixes, deep nesting, slow clients, and hash flooding. | MIT | — |
| [`rust-cryptography-hygiene`](skills/rust-cryptography-hygiene/SKILL.md) | Use cryptography correctly: authenticated encryption, unique nonces, cryptographic RNGs, password hashing, key derivation, and no hand-written primitives. | MIT | — |

### 10. Macros, Tooling, Docs & CI/CD

| Skill | What it does | Licence | Standalone repo |
| --- | --- | --- | --- |
| [`rust-declarative-macros`](skills/rust-declarative-macros/SKILL.md) | Write, review, or debug macro_rules! macros: fragment specifiers, hygiene and $crate, trailing commas, helper rules, and inspecting expansions. | MIT | — |
| [`rust-proc-macro-authoring`](skills/rust-proc-macro-authoring/SKILL.md) | Write or review procedural macros with syn, quote, and proc-macro2: crate layout, span-preserving diagnostics, generics, hygienic paths, and trybuild tests. | MIT | — |
| [`rust-build-rs-hygiene`](skills/rust-build-rs-hygiene/SKILL.md) | Write, review, or debug build.rs scripts: rerun-if directives, writing only to OUT_DIR, deterministic offline builds, native library links, and custom cfg flags. | MIT | — |
| [`rust-clippy-and-lint-configuration`](skills/rust-clippy-and-lint-configuration/SKILL.md) | Configure rustc and Clippy lints in Cargo.toml and workspace.lints, use #[expect] with reasons, tune clippy.toml, and ratchet lints onto existing crates. | MIT | — |
| [`rust-rustdoc-and-intra-doc-links`](skills/rust-rustdoc-and-intra-doc-links/SKILL.md) | Write and enforce rustdoc: crate and item docs, doctests, intra-doc links, missing_docs and broken-link lints, and docs.rs metadata. | MIT | — |
| [`rust-github-actions-ci`](skills/rust-github-actions-ci/SKILL.md) | Design fast, secure, read-only GitHub Actions CI for Rust: least-privilege permissions, pinned actions, caching, fmt/clippy/test/doc jobs, and MSRV matrices. | MIT | — |
| [`rust-cross-compilation-and-release-builds`](skills/rust-cross-compilation-and-release-builds/SKILL.md) | Cross-compile and package Rust binaries with cargo-zigbuild, cross, or native runners: musl, universal macOS binaries, release profiles, and reproducible builds. | MIT | — |
| [`rust-docker-minimal-rust-images`](skills/rust-docker-minimal-rust-images/SKILL.md) | Build small, secure Docker images for Rust with multi-stage and cargo-chef builds, minimal runtime bases, non-root users, and tight .dockerignore files. | MIT | — |
| [`rust-changelog-and-release-automation`](skills/rust-changelog-and-release-automation/SKILL.md) | Set up maintainable releases: changelogs with git-cliff, version bumps and release PRs with release-plz or cargo-release, dry-run gates, tags, and artifacts. | MIT | — |
| [`rust-code-review-checklist`](skills/rust-code-review-checklist/SKILL.md) | Review a Rust diff, pull request, or snippet with a severity-ordered checklist, write actionable comments, and stay read-only unless asked to change code. | MIT | — |

### 11. Data, Time, Text, Caching & Workflows (5)

| Skill | What it does | Licence | Standalone repo |
| --- | --- | --- | --- |
| [`rust-time-and-dates`](skills/rust-time-and-dates/SKILL.md) | Handle time correctly: monotonic Instant for elapsed time and timeouts, wall-clock timestamps stored and exchanged in UTC with RFC 3339, explicit handling of time zone and DST gaps and folds, and an injected clock for deterministic tests. | MIT | — |
| [`rust-regex-and-text-processing`](skills/rust-regex-and-text-processing/SKILL.md) | Process text and regular expressions safely: compile regex::Regex once with LazyLock or OnceLock, respect UTF-8 byte, char, and grapheme boundaries when slicing or truncating, avoid catastrophic backtracking on untrusted patterns, and build strings without quadratic reallocation. | MIT | — |
| [`rust-state-machines-and-workflows`](skills/rust-state-machines-and-workflows/SKILL.md) | Model multi-step workflows, protocol states, and job lifecycles with explicit enums whose variants carry state-specific data, transitions as methods, and exhaustive matching instead of boolean flags and loosely related Option fields. | MIT | — |
| [`rust-caching-and-memoization`](skills/rust-caching-and-memoization/SKILL.md) | Add in-memory caching and memoization without unbounded growth: bounded caches with capacity, LRU-style eviction, and TTL or TTI expiry, single-flight loading to prevent cache stampedes, and explicit invalidation when underlying data changes. | MIT | — |
| [`rust-database-connection-and-transactions`](skills/rust-database-connection-and-transactions/SKILL.md) | Design correct database access in services: transaction boundaries around one atomic unit of work, deliberate isolation levels with serialization-failure retries, idempotency keys for retried writes, optimistic concurrency or row locks against lost updates, and N+1 elimination. | MIT | — |

The 12 flagship `SKILL.md` files and their `references/` folders are copied verbatim from their standalone repositories. The router and the 92 domain skills are written for this hub.

### Fixtures live in the standalone repositories

This hub ships the skill instructions and their references only. The executable Cargo fixture suites for each of the 12 flagship skills (and each skill's own `fixtures/verify.sh`) live in its standalone repository linked in the tables above. Some skill files refer to `fixtures/` paths relative to the skill folder; those paths resolve in the standalone repository, not in this hub or in an installed copy. To run a skill's fixtures, clone its standalone repository and run `sh fixtures/verify.sh` there.

## Repository layout

```
rust-agent-skills/
├── README.md
├── AGENTS.md                 # instructions for coding agents editing this hub
├── llms.txt                  # machine-readable index of the skills and hub files
├── LICENSE                   # MIT licence for this repository
├── .gitignore
├── .github/workflows/ci.yml  # read-only CI running scripts/verify.sh
├── scripts/
│   ├── install.sh            # POSIX sh installer (macOS, Linux, Git Bash, WSL)
│   ├── install.ps1           # Windows PowerShell installer
│   └── verify.sh             # hub verification script
└── skills/
    ├── using-rust-agent-skills/   # router skill
    │   ├── SKILL.md
    │   └── references/
    ├── rust-systematic-debugging/
    │   ├── SKILL.md
    │   └── references/
    ├── ...                   # 105 skill folders in total
    └── rust-safe-refactor/
        ├── SKILL.md
        ├── references/
        ├── LICENSE           # Apache-2.0 licence for this skill
        └── NOTICE            # Apache-2.0 attribution notice for this skill
```

## Prerequisites

- To install: a POSIX shell (`sh`, for example `dash` or `bash`) for `scripts/install.sh`, or Windows PowerShell for `scripts/install.ps1`.
- To use the skills: a coding agent that reads `SKILL.md` skill folders, and a Rust toolchain with `cargo` for the Cargo commands the skills describe.
- `git` to clone this repository (or download it as an archive).

## Verifying

From the repository root:

```sh
sh scripts/verify.sh
```

The script discovers every skill folder under `skills/`, checks that there are at least 105 and that each `skills/<name>/SKILL.md` has valid YAML frontmatter (`name` matching the folder, non-empty `description`), that every `references/` link in the skill files resolves, that `skills/rust-safe-refactor/LICENSE` and `NOTICE` are present, that every relative link in `README.md`, `AGENTS.md`, and `llms.txt` resolves and that `README.md` and `llms.txt` link every skill, that `scripts/install.sh` parses under `sh` and `dash`, and that `--list` and `--all --target <temporary directory>` install every discovered skill identically. It also checks that the installer rejects invalid names and that `--dry-run` writes nothing. It uses a temporary directory and removes it afterwards.

CI runs the same command on every push and pull request to `main` (see [`.github/workflows/ci.yml`](.github/workflows/ci.yml)).

## Tested Hosts

| Host | Status |
| --- | --- |
| Cursor | Not yet tested |
| Claude Code | Not yet tested |
| Codex | Not yet tested |
| Windows PowerShell (`scripts/install.ps1`) | Not yet tested |

The default target directories follow each host's documented user-level skills location; installing into them and loading the skills has not been tested end to end in any host. `scripts/install.sh` and `scripts/verify.sh` were run locally with `sh` and `dash` on Linux.

## Attribution and licence

This repository is licensed under the [MIT licence](LICENSE), `Copyright (c) 2026 innerdialogue`.

**Exception: `skills/rust-safe-refactor/` is licensed under Apache-2.0, not MIT.** Its [`LICENSE`](skills/rust-safe-refactor/LICENSE) (Apache License 2.0) and [`NOTICE`](skills/rust-safe-refactor/NOTICE) are included verbatim inside that folder, are copied along with the skill by the installers, and govern that skill. The `NOTICE` credits Caveman (https://github.com/JuliusBrussee/caveman), `skills/safe-refactor/SKILL.md`, Copyright 2026 Julius Brussee.

The 12 flagship skills name their upstream source in an Attribution section of their `SKILL.md`. Summary:

| Skill | Upstream source |
| --- | --- |
| `rust-systematic-debugging` | Adapted from [obra/superpowers](https://github.com/obra/superpowers) (MIT, Jesse Vincent) |
| `rust-codebase-architecture` | Adapted from [mattpocock/skills](https://github.com/mattpocock/skills) (MIT, Matt Pocock) |
| `rust-code-simplification` | Adapted from [addyosmani/agent-skills](https://github.com/addyosmani/agent-skills) (MIT, Addy Osmani) |
| `rust-verification-before-completion` | Adapted from [obra/superpowers](https://github.com/obra/superpowers) (MIT, Jesse Vincent) |
| `rust-safe-refactor` | Adapted from [JuliusBrussee/caveman](https://github.com/JuliusBrussee/caveman) (Apache-2.0, Julius Brussee) |
| `rust-constraint-gates` | Inspired by [addyosmani/agent-skills](https://github.com/addyosmani/agent-skills) (MIT, Addy Osmani) |
| `rust-receiving-code-review` | Inspired by [obra/superpowers](https://github.com/obra/superpowers) (MIT, Jesse Vincent) |
| `rust-deprecation-migration` | Inspired by [addyosmani/agent-skills](https://github.com/addyosmani/agent-skills) (MIT, Addy Osmani) |
| `rust-finishing-a-branch` | Inspired by [obra/superpowers](https://github.com/obra/superpowers) (MIT, Jesse Vincent) |
| `rust-dependency-upgrade` | Inspired by [wshobson/agents](https://github.com/wshobson/agents) (MIT, Seth Hobson) |
| `rust-test-driven-development` | Inspired by [obra/superpowers](https://github.com/obra/superpowers) (MIT, Jesse Vincent) |
| `rust-performance-optimization` | Inspired by [addyosmani/agent-skills](https://github.com/addyosmani/agent-skills) (MIT, Addy Osmani) |

The router and the 92 domain skills are original to this repository and are covered by the root MIT licence.
