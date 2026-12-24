# Skill Catalogue

One hundred and five skills (100+): categories 1-10 hold 10 skills each, and category 11 holds 5 bonus skills. The collection is the `using-rust-agent-skills` router, the 12 flagship workflow skills, and 92 focused domain skills. Paths are relative to the collection root (`skills/<name>/SKILL.md`). Load one skill by default, two only when the task spans two concerns.

## 1. Core Engineering & Workflow

| Skill | Scope | Do not use for |
|---|---|---|
| `using-rust-agent-skills` | Pick the skill(s) for a Rust task with minimal loading. | Doing the task itself. |
| `rust-systematic-debugging` | Root-cause runtime misbehaviour (panics, failing or flaky tests, wrong results, async hangs, suspected UB) with evidence before fixing. | Compile or borrow-checker errors; read-only diff reviews. |
| `rust-test-driven-development` | Strict Red-Green-Refactor with `cargo test`: unit, integration, doc-tests, and compile-time contracts, proving red before green. | Code that already works and only needs restructuring. |
| `rust-safe-refactor` | Behaviour-preserving restructuring with characterization tests and small reversible steps. | Fixing bugs or adding features. |
| `rust-code-simplification` | Clarity refactors of working code without behaviour change. | Performance work (that is `rust-performance-optimization`). |
| `rust-constraint-gates` | Encode rules as lints, type invariants, boundaries, and architecture tests, with ratchet rollout. | One-off fixes. |
| `rust-receiving-code-review` | Classify, verify, apply, or push back on review feedback with Cargo evidence. | Writing the review of someone else's code. |
| `rust-verification-before-completion` | Fresh Cargo gates and Passed/Failed/Not run evidence before claiming done. | Diagnosing the failure itself. |
| `rust-finishing-a-branch` | Pre-handoff Cargo gate, diff hygiene, and merge/PR/keep/discard decision. | Pushing, merging, or deleting without explicit user direction. |
| `rust-dependency-upgrade` | Incremental Cargo dependency upgrades, risk triage, verification and rollback. | Changing your own public API. |

## 2. Ownership, Types & Compiler Mastery

| Skill | Scope | Do not use for |
|---|---|---|
| `rust-borrow-checker-fixes` | Fix `E0382`, `E0499`, `E0502`, `E0505`, `E0506`, `E0507`, `E0597` and relatives by restructuring ownership. | Runtime logic bugs. |
| `rust-lifetime-elision-and-bounds` | Elision rules, explicit lifetimes, HRTBs, variance, `'static`. | General borrow conflicts with no lifetime question. |
| `rust-trait-design-and-coherence` | Trait shape, orphan rule, coherence, sealing, extension traits, dyn compatibility. | Choosing between generics and trait objects only (see generics skill). |
| `rust-typestate-and-newtypes` | Typestate machines, validated newtypes, units, `PhantomData`. | Enforcing team-wide rules mechanically (see `rust-constraint-gates`). |
| `rust-error-handling-design` | Error type design, `thiserror`/`anyhow` choice, sources and context. | Debugging a specific runtime error. |
| `rust-generics-and-associated-types` | Type parameters vs associated types, GATs, `impl Trait`, `dyn Trait`, turbofish. | Trait coherence conflicts. |
| `rust-enums-and-pattern-matching` | Enum modelling, exhaustiveness, `match` vs combinators, `let ... else`. | Type-state transitions enforced by the type system (see typestate skill). |
| `rust-interior-mutability` | `Cell`, `RefCell`, `OnceLock`, `Mutex`, `RwLock`, atomics, async lock hazards. | Choosing `Rc` vs `Arc` for sharing (see smart pointers skill). |
| `rust-smart-pointers-and-cow` | `Box`, `Rc`, `Arc`, `Weak`, `Cow`, cycles, indirection. | Mutation through shared references in detail (see interior mutability skill). |
| `rust-pin-and-unpin` | `Pin`, `Unpin`, structural pinning, `Box::pin`, `pin!`. | Ordinary async bugs that do not involve pinning. |

## 3. Architecture, Crates & Workspaces

| Skill | Scope | Do not use for |
|---|---|---|
| `rust-codebase-architecture` | Audit shallow or leaky module and crate seams, produce a deepening report, refactor a chosen candidate. | Single-function cleanups. |
| `rust-workspace-layout` | Create, restructure, or review multi-crate Cargo workspaces: virtual versus root-package manifests, workspace dependency and package inheritance, and crate splitting. | Auditing shallow module seams inside crates (see `rust-codebase-architecture`). |
| `rust-feature-flags-and-additive-features` | Add, rename, or review Cargo features so they stay strictly additive, using dep: optional dependencies and feature forwarding, and test the feature matrix. | General dependency upgrades (see `rust-dependency-upgrade`). |
| `rust-public-api-design` | Design or review a library's public API: flexible parameter and return types, builders, #[must_use], #[non_exhaustive], and sealed traits. | Deciding whether a change is a semver break (see `rust-semver-and-breaking-changes`). |
| `rust-semver-and-breaking-changes` | Decide whether a library change is breaking under Cargo's SemVer rules and plan version bumps and releases. | Deprecating and migrating an API in place (see `rust-deprecation-migration`). |
| `rust-deprecation-migration` | Semver-safe deprecation, shims, parity tests, planned major removal. | Upgrading third-party dependencies. |
| `rust-msrv-management` | Set, enforce, and bump a crate's minimum supported Rust version (MSRV) with rust-version, the MSRV-aware resolver, and CI checks. | Bumping dependency versions in general (see `rust-dependency-upgrade`). |
| `rust-crate-publishing-checklist` | Prepare and verify a crate before publishing to crates.io: manifest metadata, packaged contents, docs.rs builds, examples, and yanking. | Finishing a Git branch or PR (see `rust-finishing-a-branch`). |
| `rust-module-visibility-and-reexports` | Control module visibility (pub, pub(crate), pub(super)) and design a clean crate facade with pub use re-exports. | Large architectural audits across a workspace (see `rust-codebase-architecture`). |
| `rust-zero-dependency-design` | Decide when std, core, or alloc beats adding a crate, replace micro-crates with standard APIs, and keep dependency trees small. | Shrinking the compiled binary (see `rust-binary-size-reduction`). |

## 4. Async, Tokio & Concurrency

| Skill | Scope | Do not use for |
|---|---|---|
| `rust-async-architecture` | Decide between async Rust and OS threads, structure async/sync boundaries, and design runtime-agnostic crates. | Fixing a specific async bug in existing code. |
| `rust-tokio-runtime-and-tasks` | Spawn and supervise Tokio tasks with JoinSet or structured concurrency, handle Send + 'static bounds, and choose runtime flavours. | Designing the overall async/sync boundary (see `rust-async-architecture`). |
| `rust-async-cancellation-safety` | Write or review tokio::select! loops, timeouts, and cancellable workflows so dropped futures do not lose data or break invariants. | Testing cancellation behaviour (see `rust-async-testing`). |
| `rust-channels-and-backpressure` | Choose async channels (mpsc, oneshot, broadcast, watch), bound them to prevent unbounded growth, and design backpressure and drop semantics. | Stream combinators and stream buffering (see `rust-streams-and-backpressure`). |
| `rust-deadlock-and-lock-contention` | Fix or prevent deadlocks and lock contention, avoid Mutex guards held across .await, choose std versus tokio locks, and diagnose hung tasks. | Choosing interior-mutability types in single-threaded code (see `rust-interior-mutability`). |
| `rust-graceful-shutdown` | Implement graceful shutdown in async services: SIGINT/SIGTERM, cancellation signals, draining tasks with timeouts, and flush and drop order. | General task spawning (see `rust-tokio-runtime-and-tasks`). |
| `rust-streams-and-backpressure` | Work with futures::Stream and tokio_stream: bound concurrency with buffered or buffer_unordered and avoid unbounded collect memory spikes. | Plain channel selection (see `rust-channels-and-backpressure`). |
| `rust-blocking-in-async` | Find and fix blocking code inside async tasks with spawn_blocking, rayon handoff, and blocking budgets. | CPU parallelism design with rayon itself (see `rust-rayon-data-parallelism`). |
| `rust-rayon-data-parallelism` | Parallelise CPU-bound workloads with rayon, avoid false sharing and oversubscription, and bridge rayon with Tokio. | Async task concurrency (see `rust-tokio-runtime-and-tasks`). |
| `rust-atomics-and-memory-ordering` | Write or review lock-free atomics, choose memory orderings, implement CAS loops, and decide when a Mutex is simpler and safer. | Ordinary shared mutation behind locks (see `rust-interior-mutability`). |

## 5. Performance, Memory & Profiling

| Skill | Scope | Do not use for |
|---|---|---|
| `rust-performance-optimization` | Measure-first `--release` optimization with deterministic work metrics. | Speculative tuning without measurements. |
| `rust-allocation-reduction` | Remove avoidable heap allocations from hot paths with capacity reservation, buffer reuse, Cow, and the entry API. | End-to-end measure-first optimisation workflow (see `rust-performance-optimization`). |
| `rust-criterion-benchmarking` | Write trustworthy criterion microbenchmarks, avoid optimised-away workloads, and compare versions or implementations. | Finding where time is spent in production (see `rust-flamegraph-and-cpu-profiling`). |
| `rust-flamegraph-and-cpu-profiling` | Profile Rust programs measure-first with cargo-flamegraph, perf, samply, and dhat heap profiling, and read the results. | Microbenchmarking a specific function (see `rust-criterion-benchmarking`). |
| `rust-zero-copy-parsing` | Parse and pass data by borrowing slices instead of copying, using serde borrow, Cow, and bytes::Bytes. | General allocation hygiene outside parsing (see `rust-allocation-reduction`). |
| `rust-iterators-and-collect-costs` | Cut iterator and collect costs: avoid intermediate collections, preserve size hints, and reuse buffers. | Clarity-only iterator rewrites (see `rust-code-simplification`). |
| `rust-binary-size-reduction` | Shrink release binaries and WASM modules with measured profile changes, bloat audits, monomorphization outlining, and feature trimming. | Speeding up runtime execution. |
| `rust-compile-time-optimization` | Diagnose and reduce slow builds and rebuilds using timings, llvm-lines, faster linkers, and workspace and generics hygiene. | Runtime performance of the compiled program. |
| `rust-simd-and-autovectorization` | Speed up numeric and byte loops by helping LLVM auto-vectorize, and decide when explicit SIMD is justified. | Data layout changes for cache locality (see `rust-cache-friendly-data-layout`). |
| `rust-cache-friendly-data-layout` | Lay out data so hot loops touch fewer cache lines, using compact structs, struct-of-arrays, and arenas. | Choosing smart pointers for ownership (see `rust-smart-pointers-and-cow`). |

## 6. Testing, Fuzzing & Reliability

| Skill | Scope | Do not use for |
|---|---|---|
| `rust-property-based-testing` | Write invariant-based property tests with proptest, build strategies, shrink failures, and commit regression seeds. | Example-driven Red-Green-Refactor workflow (see `rust-test-driven-development`). |
| `rust-fuzz-testing` | Write and run coverage-guided fuzz targets with cargo-fuzz and arbitrary, manage corpora, and triage crashes. | Detecting UB in unsafe code specifically (see `rust-miri-ub-checking`). |
| `rust-miri-ub-checking` | Run Miri on unsafe code to detect undefined behaviour such as aliasing violations, uninitialised reads, and provenance errors. | Runtime debugging of safe code (see `rust-systematic-debugging`). |
| `rust-snapshot-testing` | Write reviewable snapshot tests with insta, redact non-deterministic fields, and review snapshots in CI. | Property or fuzz testing. |
| `rust-mocking-and-test-doubles` | Design testable boundaries with in-memory fakes, thin traits, and dependency injection, including fault injection. | Writing the tests test-first (see `rust-test-driven-development`). |
| `rust-async-testing` | Write fast, deterministic async tests with Tokio paused time, timeouts, and explicit cancellation checks. | Fixing the cancellation bug itself (see `rust-async-cancellation-safety`). |
| `rust-doctest-and-examples` | Write runnable doc-tests and Cargo examples that stay accurate in CI, with honest no_run, compile_fail, and hidden setup. | Compile-fail contract tests at scale (see `rust-compile-fail-tests`). |
| `rust-compile-fail-tests` | Verify negative type-system guarantees with trybuild UI tests and compile_fail doc-tests. | Ordinary runtime tests. |
| `rust-mutation-testing` | Use cargo-mutants to measure test effectiveness and triage surviving mutants. | Diagnosing intermittent failures (see `rust-flaky-test-elimination`). |
| `rust-flaky-test-elimination` | Diagnose and eliminate flaky tests caused by shared state, env races, ports, temp directories, timing, or iteration order. | Root-causing a deterministic runtime bug (see `rust-systematic-debugging`). |

## 7. Web Services, APIs & Databases

| Skill | Scope | Do not use for |
|---|---|---|
| `rust-axum-service-design` | Design and refactor Axum services: router composition, shared state, typed extractors, error responses, Tower layers, and handler tests. | Outbound HTTP clients (see `rust-http-client-resilience`). |
| `rust-http-client-resilience` | Build resilient reqwest HTTP clients with connection pools, timeouts, bounded retries with backoff, and streaming limits. | Server-side handlers and routing (see `rust-axum-service-design`). |
| `rust-serde-serialization-patterns` | Serialise and deserialise with serde: enum tagging, wire versioning, custom implementations, and JSON pitfalls. | Zero-copy deserialisation for performance (see `rust-zero-copy-parsing`). |
| `rust-sqlx-queries-and-migrations` | Write and migrate sqlx queries: pool sizing, transactions, compile-time checked queries, and offline mode. | HTTP layer design (see `rust-axum-service-design`). |
| `rust-auth-and-session-security` | Implement authentication, password hashing, JWT validation, session cookies, and RBAC guards securely. | General input shape validation (see `rust-input-validation-at-boundaries`). |
| `rust-input-validation-at-boundaries` | Enforce parse-don't-validate at HTTP, CLI, and message boundaries with validated newtypes, size limits, and structured errors. | Authentication and authorisation (see `rust-auth-and-session-security`). |
| `rust-structured-logging-and-tracing` | Set up structured logging with tracing: subscribers, EnvFilter, spans across async tasks, and PII redaction. | Distributed traces and metrics export (see `rust-opentelemetry-instrumentation`). |
| `rust-opentelemetry-instrumentation` | Wire OpenTelemetry tracing and metrics with OTLP export, context propagation, low-cardinality labels, and sampling. | Local log formatting and filtering (see `rust-structured-logging-and-tracing`). |
| `rust-graphql-and-grpc-services` | Build tonic gRPC and async-graphql APIs with deadlines, error mapping, streaming backpressure, and DataLoaders. | REST services with axum (see `rust-axum-service-design`). |
| `rust-rate-limiting-and-middleware` | Configure Tower middleware with correct ordering, per-key rate limiting, concurrency limits, timeouts, and load shedding. | Application-level handler logic. |

## 8. CLI, Systems, IO & Networking

| Skill | Scope | Do not use for |
|---|---|---|
| `rust-clap-cli-design` | Design or refactor clap CLIs with derive (Parser, Subcommand, ValueEnum): flag/env precedence, shell completions, and separating parsing from testable library logic. | Non-CLI configuration loading (see `rust-config-and-env-loading`). |
| `rust-filesystem-and-path-safety` | Handle Path/PathBuf safely: prevent path traversal and symlink escapes, write files atomically, handle non-UTF-8 paths, and avoid filesystem TOCTOU races. | General input validation at service boundaries (see `rust-input-validation-at-boundaries`). |
| `rust-buffered-io-and-streaming` | Optimise or fix buffered I/O (BufReader, BufWriter), flush safely before drop, reuse line buffers, and stream large files without running out of memory. | Async streams and backpressure (see `rust-streams-and-backpressure`). |
| `rust-process-and-signal-handling` | Spawn subprocesses safely with std or tokio Command: avoid shell injection and pipe deadlocks, enforce timeouts and kill_on_drop, and handle OS signals. | Async service shutdown orchestration (see `rust-graceful-shutdown`). |
| `rust-config-and-env-loading` | Load layered configuration (defaults, file, env, CLI flags) with strict serde deserialisation, startup validation, and secrets kept out of files and logs. | Storing secrets safely in memory (see `rust-secrets-and-zeroize`). |
| `rust-tcp-udp-and-tls-networking` | Write TCP, UDP, and rustls TLS networking code with message framing, partial read/write handling, timeouts, and safe certificate verification. | HTTP client resilience with reqwest (see `rust-http-client-resilience`). |
| `rust-cross-platform-portability` | Write or audit portable Rust across Linux, macOS, and Windows: path separators, line endings, case sensitivity, and clean cfg(unix)/cfg(windows) isolation. | Cross-compiling release binaries (see `rust-cross-compilation-and-release-builds`). |
| `rust-terminal-ux-and-exit-codes` | Design CLI terminal output: separate stdout data from stderr diagnostics, detect TTYs, respect NO_COLOR, support --json, and return conventional exit codes. | CLI argument parsing itself (see `rust-clap-cli-design`). |
| `rust-parser-combinators` | Write zero-copy parsers with winnow or nom, produce contextual parse errors, avoid exponential backtracking, and enforce nesting and input size limits. | Parser performance through borrowing alone (see `rust-zero-copy-parsing`). |
| `rust-embedded-and-no-std` | Write or port no_std and embedded crates: core versus alloc, fixed-capacity collections such as heapless, panic-free paths, and an additive std feature. | Minimising dependencies in std crates (see `rust-zero-dependency-design`). |

## 9. Unsafe Rust, FFI & Security Auditing

| Skill | Scope | Do not use for |
|---|---|---|
| `rust-unsafe-soundness-audit` | Audit unsafe code for undefined behaviour (aliasing, provenance, alignment, validity, MaybeUninit, Send/Sync, FFI), wrap it in sound safe APIs, and check with Miri. | Running Miri itself as the main task (see `rust-miri-ub-checking`). |
| `rust-safety-comments-and-invariants` | Write or review # Safety docs, // SAFETY comments, and safety invariants, and enable Clippy lints for undocumented unsafe code. | Proving the unsafe code is sound (see `rust-unsafe-soundness-audit`). |
| `rust-c-ffi-bindgen-and-abi` | Write or review Rust/C boundaries: extern C, repr(C), C strings, opaque handles, null checks, panic containment, and bindgen or cbindgen setup. | Python bindings (see `rust-python-pyo3-bindings`) or WebAssembly (see `rust-wasm-and-wasm-bindgen`). |
| `rust-python-pyo3-bindings` | Build Python extension modules with PyO3: pyclass and pyfunction APIs, GIL handling, mapping errors to Python exceptions, and packaging wheels with maturin. | C ABI design (see `rust-c-ffi-bindgen-and-abi`). |
| `rust-wasm-and-wasm-bindgen` | Compile Rust to WebAssembly with wasm-bindgen: JS boundary costs, unsupported std APIs on wasm32, and shrinking .wasm size. | General binary size reduction (see `rust-binary-size-reduction`). |
| `rust-supply-chain-and-cargo-audit` | Audit dependencies for vulnerabilities, yanked or unmaintained crates, licence issues, duplicates, and untrusted sources with cargo-audit and cargo-deny. | Planning dependency upgrades (see `rust-dependency-upgrade`). |
| `rust-secrets-and-zeroize` | Handle keys, tokens, and passwords safely: secret wrappers, zeroize on drop, redacted Debug output, no secrets in logs, and constant-time comparison. | Authentication and session design (see `rust-auth-and-session-security`). |
| `rust-integer-overflow-and-panic-freedom` | Prevent panics, wrapping, and truncation on critical paths: overflow checks, bounds and UTF-8 boundary checks, safe casts, and panic-freedom lints. | DoS through resource exhaustion (see `rust-dos-and-unbounded-input-defense`). |
| `rust-dos-and-unbounded-input-defense` | Defend parsers, decoders, and servers against resource exhaustion from untrusted input: decompression bombs, length prefixes, deep nesting, slow clients, and hash flooding. | Rate limiting middleware (see `rust-rate-limiting-and-middleware`). |
| `rust-cryptography-hygiene` | Use cryptography correctly: authenticated encryption, unique nonces, cryptographic RNGs, password hashing, key derivation, and no hand-written primitives. | Password and JWT handling in web auth (see `rust-auth-and-session-security`). |

## 10. Macros, Tooling, Docs & CI/CD

| Skill | Scope | Do not use for |
|---|---|---|
| `rust-declarative-macros` | Write, review, or debug macro_rules! macros: fragment specifiers, hygiene and $crate, trailing commas, helper rules, and inspecting expansions. | Procedural macros (see `rust-proc-macro-authoring`). |
| `rust-proc-macro-authoring` | Write or review procedural macros with syn, quote, and proc-macro2: crate layout, span-preserving diagnostics, generics, hygienic paths, and trybuild tests. | Declarative macro_rules! macros (see `rust-declarative-macros`). |
| `rust-build-rs-hygiene` | Write, review, or debug build.rs scripts: rerun-if directives, writing only to OUT_DIR, deterministic offline builds, native library links, and custom cfg flags. | Slow build diagnosis in general (see `rust-compile-time-optimization`). |
| `rust-clippy-and-lint-configuration` | Configure rustc and Clippy lints in Cargo.toml and workspace.lints, use #[expect] with reasons, tune clippy.toml, and ratchet lints onto existing crates. | Turning project rules into broader enforced gates (see `rust-constraint-gates`). |
| `rust-rustdoc-and-intra-doc-links` | Write and enforce rustdoc: crate and item docs, doctests, intra-doc links, missing_docs and broken-link lints, and docs.rs metadata. | Keeping doctests runnable in CI (see `rust-doctest-and-examples`). |
| `rust-github-actions-ci` | Design fast, secure, read-only GitHub Actions CI for Rust: least-privilege permissions, pinned actions, caching, fmt/clippy/test/doc jobs, and MSRV matrices. | Supply-chain checks in CI (see `rust-supply-chain-and-cargo-audit`). |
| `rust-cross-compilation-and-release-builds` | Cross-compile and package Rust binaries with cargo-zigbuild, cross, or native runners: musl, universal macOS binaries, release profiles, and reproducible builds. | Portable source code across platforms (see `rust-cross-platform-portability`). |
| `rust-docker-minimal-rust-images` | Build small, secure Docker images for Rust with multi-stage and cargo-chef builds, minimal runtime bases, non-root users, and tight .dockerignore files. | Release profile tuning alone (see `rust-cross-compilation-and-release-builds`). |
| `rust-changelog-and-release-automation` | Set up maintainable releases: changelogs with git-cliff, version bumps and release PRs with release-plz or cargo-release, dry-run gates, tags, and artifacts. | Deciding whether a change is breaking (see `rust-semver-and-breaking-changes`). |
| `rust-code-review-checklist` | Review a Rust diff, pull request, or snippet with a severity-ordered checklist, write actionable comments, and stay read-only unless asked to change code. | Acting on review feedback you received (see `rust-receiving-code-review`). |

## 11. Data, Time, Text, Caching & Workflows (5)

| Skill | Scope | Do not use for |
|---|---|---|
| `rust-time-and-dates` | Monotonic vs wall clocks, elapsed time and timeouts, UTC and RFC 3339 timestamps, time zones, DST gaps and folds, and injectable clocks for deterministic tests. | Deterministic async tests with Tokio paused time as the main topic (see `rust-async-testing`). |
| `rust-regex-and-text-processing` | Compile `regex::Regex` once with `LazyLock`/`OnceLock`, respect UTF-8 byte, char, and grapheme boundaries, avoid catastrophic backtracking, and build strings linearly. | Structured grammars and parser combinators (see `rust-parser-combinators`). |
| `rust-state-machines-and-workflows` | Model workflows, protocol states, and job lifecycles with enums that carry state-specific data, explicit transitions, and exhaustive matching. | Compile-time typestate that makes invalid states unrepresentable (see `rust-typestate-and-newtypes`). |
| `rust-caching-and-memoization` | Bounded in-memory caches and memoization: capacity, LRU-style eviction, TTL/TTI expiry, single-flight loading against stampedes, and explicit invalidation. | Cache-friendly memory layout and locality (see `rust-cache-friendly-data-layout`). |
| `rust-database-connection-and-transactions` | Transaction boundaries, isolation levels and serialization retries, idempotency keys, optimistic concurrency or row locks, N+1 elimination, and repository boundaries. | sqlx query syntax, compile-time checked queries, and migrations (see `rust-sqlx-queries-and-migrations`). |
