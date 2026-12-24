# Skill Catalogue

Seventy skills in 7 categories of 10: the `using-rust-agent-skills` router, the 12 flagship workflow skills, and 57 focused domain skills. Paths are relative to the collection root (`skills/<name>/SKILL.md`). Load one skill by default, two only when the task spans two concerns.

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
