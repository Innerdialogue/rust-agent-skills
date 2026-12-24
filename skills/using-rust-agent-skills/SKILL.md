---
name: using-rust-agent-skills
description: Route a Rust task or compiler/runtime symptom to the right skill in the rust-agent-skills collection. Use at the start of a Rust task when it is unclear which skill applies, when a rustc error code or failure mode could belong to several skills, or when asked which Rust skill to load. Maps tasks to all 105 skills (100+) across 11 categories (core workflow, ownership and types, crates and workspaces, async and concurrency, performance, testing, web and databases, CLI and systems, unsafe and security, macros, tooling, and CI/CD, and data, time, text, caching, and workflows), loads only the 1-2 skills the task needs, and hands back control when no skill fits.
---

# Using Rust Agent Skills

## Overview

This is the router for the `rust-agent-skills` collection. It decides which skill (if any) a Rust task needs, so the agent loads the smallest useful set of instructions instead of reading the whole collection.

**Core principle:** load the least context that covers the task. One skill is the default; two only when the task genuinely spans two concerns; zero when the task is ordinary Rust work with no matching skill.

## When to Use

- A Rust task arrives and you do not yet know which skill applies.
- The user pastes a `rustc` error, a failing Cargo gate, or a design question and wants the right workflow.
- A task changes phase (for example, a compile fix turns into a refactor, or a feature is coded and now needs a completion check).
- Someone asks what the collection contains or which skill covers a topic.

**When NOT to use:** the user already named a skill, or the task is trivial (a typo, a rename, a one-line question). Just do the work.

## Routing Rules

1. **Identify the task type first, the symptom second.** "Review this diff", "fix this error", "finish this branch", and "upgrade this dependency" are different workflows even in the same crate.
2. **Match on the strongest signal.** An explicit request ("review", "refactor", "optimize") beats an error code; an error code beats a vague description.
3. **Prefer the workflow skill when the task is about process, and the domain skill when it is about Rust semantics or a specific technology.** Fixing `E0502` is `rust-borrow-checker-fixes`; "find out why this test fails intermittently" is `rust-systematic-debugging`.
4. **Load at most two skills.** If three seem relevant, pick the one that owns the main deliverable and name the others as follow-ups instead of loading them.
5. **Read `SKILL.md` first.** Open a skill's `references/*.md` only when the step you are on points to it or the `SKILL.md` does not answer the question.
6. **Do not chain skills speculatively.** Load a follow-up skill only when the current phase is finished and the next phase starts.
7. **No match means no skill.** Say so briefly and proceed with normal Rust practice; do not force a skill onto unrelated work.
8. **Respect each skill's own permissions.** Several skills are read-only by default (reviews, architecture reports) or stop before irreversible Git actions (finishing a branch). The router never widens what a skill allows.

## Routing Map

### By request or task type (Core Engineering & Workflow)

| Task or phrasing | Load |
|---|---|
| "Which skill should I use?", unsure where to start | `using-rust-agent-skills` (this skill) |
| Code compiles but misbehaves: panic, wrong result, failing or flaky test, async hang or deadlock, suspected UB | `rust-systematic-debugging` |
| Find new features or bug fixes test-first; "do it TDD" | `rust-test-driven-development` |
| Restructure working code (extract modules, move ownership boundaries) without changing behaviour | `rust-safe-refactor` |
| Make working code clearer: flatten nesting, simplify iterators, remove noise | `rust-code-simplification` |
| Audit crate or workspace module and crate seams; deepening report | `rust-codebase-architecture` |
| Turn conventions or recurring review findings into enforced lints, types, or architecture tests | `rust-constraint-gates` |
| Act on PR review comments for Rust code; decide which to apply or push back on | `rust-receiving-code-review` |
| Deprecate an API and migrate callers without semver breaks | `rust-deprecation-migration` |
| Upgrade dependencies or workspace versions safely | `rust-dependency-upgrade` |
| Rust is slow; performance budget or regression | `rust-performance-optimization` (then a focused performance skill below if the bottleneck is known) |
| Before saying "done", "fixed", or "ready" | `rust-verification-before-completion` |
| Prepare a branch for merge or PR handoff; decide merge, PR, keep, or discard | `rust-finishing-a-branch` |

### By compiler error or language topic (Ownership, Types & Compiler Mastery)

| Signal | Load |
|---|---|
| `E0382`, `E0499`, `E0502`, `E0505`, `E0506`, `E0507`, `E0509`, `E0597`, "use of moved value", "cannot borrow" | `rust-borrow-checker-fixes` |
| `E0106` missing lifetime specifier, lifetime annotations, `for<'a>`, variance, `'static` bounds | `rust-lifetime-elision-and-bounds` |
| Trait design, `E0117` orphan rule, `E0119` conflicting implementations, sealed or extension traits, `E0038` not dyn compatible | `rust-trait-design-and-coherence` |
| Encode states, validated inputs, or units in types; newtypes, typestate, `PhantomData`, `NonZero*` | `rust-typestate-and-newtypes` |
| Design error types; `thiserror` vs `anyhow`; `#[from]`/`#[source]`; `unwrap` in library code | `rust-error-handling-design` |
| Generic parameters vs associated types, GATs, `impl Trait` vs `dyn Trait`, turbofish, over-generic APIs | `rust-generics-and-associated-types` |
| Model states with enums, `E0004` non-exhaustive patterns, `match` vs combinators, `let ... else`, catch-all bugs | `rust-enums-and-pattern-matching` |
| Choose `Cell`, `RefCell`, `OnceLock`, `Mutex`, `RwLock`, atomics; `BorrowMutError`; lock held across `.await` | `rust-interior-mutability` |
| Choose `Box`, `Rc`, `Arc`, `Weak`, `Cow`; reference cycles; needless heap indirection | `rust-smart-pointers-and-cow` |
| `Pin`, `Unpin`, `!Unpin`, `Box::pin` vs `pin!`, self-referential types, pinned futures | `rust-pin-and-unpin` |

### By architecture, crates, and workspaces topic

| Signal | Load |
|---|---|
| Multi-crate workspace layout, virtual manifests, `[workspace.dependencies]`, splitting crates | `rust-workspace-layout` |
| Cargo features, additive features, `dep:` optional dependencies, feature unification | `rust-feature-flags-and-additive-features` |
| Public API shape of a library: parameter and return types, builders, `#[must_use]`, `#[non_exhaustive]` | `rust-public-api-design` |
| "Is this change breaking?", which version to bump, release planning | `rust-semver-and-breaking-changes` |
| Set, enforce, or bump the MSRV; `rust-version`; MSRV-aware resolver | `rust-msrv-management` |
| Prepare a crate for crates.io: metadata, `cargo package`, docs.rs, yanking | `rust-crate-publishing-checklist` |
| `pub` vs `pub(crate)`, re-exports, crate facade, leaked internal types | `rust-module-visibility-and-reexports` |
| Whether to add a dependency at all; replace micro-crates with `std` | `rust-zero-dependency-design` |

### By async, Tokio, and concurrency topic

| Signal | Load |
|---|---|
| Async vs threads, async/sync boundaries, runtime-agnostic crate design | `rust-async-architecture` |
| `tokio::spawn`, `JoinSet`, task supervision, `Send + 'static` task errors, runtime flavours | `rust-tokio-runtime-and-tasks` |
| `tokio::select!`, timeouts, dropped futures losing data, cancellation safety | `rust-async-cancellation-safety` |
| Choosing mpsc/oneshot/broadcast/watch, unbounded channel growth, backpressure, load shedding | `rust-channels-and-backpressure` |
| Deadlock, hung tasks, lock contention, lock ordering, `MutexGuard` held across `.await` | `rust-deadlock-and-lock-contention` |
| SIGINT/SIGTERM handling, draining in-flight work, `CancellationToken`, shutdown flush order | `rust-graceful-shutdown` |
| `Stream`, `buffer_unordered`, bounded stream concurrency, stream memory spikes | `rust-streams-and-backpressure` |
| Blocking calls or CPU-heavy loops starving the runtime; `spawn_blocking` | `rust-blocking-in-async` |
| Data parallelism with rayon, `par_iter`, oversubscription, rayon/Tokio bridge | `rust-rayon-data-parallelism` |
| Lock-free atomics, memory orderings, CAS loops | `rust-atomics-and-memory-ordering` |

### By performance, memory, and profiling topic

| Signal | Load |
|---|---|
| Per-iteration `String`/`Vec` allocations, buffer reuse, `with_capacity` | `rust-allocation-reduction` |
| Writing or reviewing criterion benchmarks, suspicious speed-ups | `rust-criterion-benchmarking` |
| Find the bottleneck: flamegraphs, perf, samply, dhat heap profiles | `rust-flamegraph-and-cpu-profiling` |
| Borrow instead of copy in parsers; `#[serde(borrow)]`, `Cow`, `Bytes` | `rust-zero-copy-parsing` |
| Intermediate `.collect()` calls, lost `size_hint`, iterator allocation costs | `rust-iterators-and-collect-costs` |
| Binary or `.wasm` too large; size profiles, `cargo bloat` | `rust-binary-size-reduction` |
| Slow `cargo build`/`check` or linking; build timings, linkers | `rust-compile-time-optimization` |
| Auto-vectorization, explicit SIMD | `rust-simd-and-autovectorization` |
| Cache misses, struct layout, struct-of-arrays, arenas | `rust-cache-friendly-data-layout` |

### By testing, fuzzing, and reliability topic

| Signal | Load |
|---|---|
| Property tests with proptest, invariants, strategies, shrinking | `rust-property-based-testing` |
| Fuzzing parsers or untrusted input with cargo-fuzz, corpus, crash triage | `rust-fuzz-testing` |
| Check unsafe code for undefined behaviour with Miri | `rust-miri-ub-checking` |
| Snapshot tests with insta, redactions, snapshot review | `rust-snapshot-testing` |
| Mocks, fakes, test doubles, dependency injection for I/O boundaries | `rust-mocking-and-test-doubles` |
| Deterministic async tests, `start_paused`, `tokio::time::advance` | `rust-async-testing` |
| Doc-tests and `examples/` that must stay runnable in CI | `rust-doctest-and-examples` |
| Compile-fail tests with trybuild or `compile_fail` doc-tests | `rust-compile-fail-tests` |
| Mutation testing with cargo-mutants, surviving mutants | `rust-mutation-testing` |
| Tests that pass and fail nondeterministically; shared state, ports, timing, ordering | `rust-flaky-test-elimination` |

### By web services, APIs, and databases topic

| Signal | Load |
|---|---|
| Axum routers, state, extractors, error responses, handler tests | `rust-axum-service-design` |
| Outbound HTTP with reqwest: timeouts, retries, backoff, streaming limits | `rust-http-client-resilience` |
| serde attributes, enum tagging, wire formats and versioning | `rust-serde-serialization-patterns` |
| sqlx queries, pools, transactions, migrations, offline mode | `rust-sqlx-queries-and-migrations` |
| Authentication, password hashing, JWT, session cookies, RBAC | `rust-auth-and-session-security` |
| Validate untrusted input at HTTP/CLI/message boundaries; payload limits | `rust-input-validation-at-boundaries` |
| `tracing` setup, subscribers, `RUST_LOG`, structured fields, PII in logs | `rust-structured-logging-and-tracing` |
| OpenTelemetry, OTLP export, trace context propagation, metrics cardinality | `rust-opentelemetry-instrumentation` |
| tonic gRPC or async-graphql services | `rust-graphql-and-grpc-services` |
| Tower middleware ordering, rate limiting, concurrency limits, load shedding | `rust-rate-limiting-and-middleware` |

### By CLI, systems, IO, and networking topic

| Signal | Load |
|---|---|
| clap CLI design: derive Parser/Subcommand/ValueEnum, flag/env precedence, shell completions, CLI/library separation | `rust-clap-cli-design` |
| Path/PathBuf handling, path traversal or symlink escapes, atomic file writes, non-UTF-8 paths, filesystem TOCTOU | `rust-filesystem-and-path-safety` |
| BufReader/BufWriter, flushing before drop, line buffer reuse, bounded reads with take(), streaming large files | `rust-buffered-io-and-streaming` |
| Spawning subprocesses with Command, shell injection, pipe deadlocks, child timeouts, kill_on_drop, OS signals | `rust-process-and-signal-handling` |
| Layered config (defaults, file, env, flags), deny_unknown_fields, startup validation, secrets in config | `rust-config-and-env-loading` |
| TcpListener/TcpStream/UdpSocket, rustls, message framing, partial reads/writes, socket timeouts, certificate verification | `rust-tcp-udp-and-tls-networking` |
| Portable code across Linux, macOS, Windows: separators, line endings, case sensitivity, cfg(unix)/cfg(windows) | `rust-cross-platform-portability` |
| stdout vs stderr, TTY detection, NO_COLOR, --json output, ExitCode conventions | `rust-terminal-ux-and-exit-codes` |
| winnow or nom parsers, contextual parse errors, backtracking blow-ups, nesting and size limits | `rust-parser-combinators` |
| #![no_std] and embedded crates, core vs alloc, heapless collections, panic-free paths, additive std feature | `rust-embedded-and-no-std` |

### By unsafe Rust, FFI, and security topic

| Signal | Load |
|---|---|
| Auditing unsafe blocks, fns, impls for UB; sound safe wrappers around unsafe; aliasing, provenance, MaybeUninit, Send/Sync | `rust-unsafe-soundness-audit` |
| # Safety docs, // SAFETY comments, safety invariants, undocumented_unsafe_blocks lint | `rust-safety-comments-and-invariants` |
| C FFI: extern C, repr(C), CStr/CString, opaque handles, catch_unwind at the boundary, bindgen/cbindgen | `rust-c-ffi-bindgen-and-abi` |
| PyO3 Python extensions, GIL handling, Python exceptions, maturin wheels | `rust-python-pyo3-bindings` |
| WebAssembly, wasm-bindgen/web-sys, JS boundary costs, unsupported std APIs on wasm32, .wasm size | `rust-wasm-and-wasm-bindgen` |
| cargo-audit, cargo-deny, RustSec advisories, yanked crates, licence policy, dependency sources | `rust-supply-chain-and-cargo-audit` |
| Secrets in memory: zeroize, secrecy wrappers, redacted Debug, secrets in logs, constant-time comparison | `rust-secrets-and-zeroize` |
| Overflow, wrapping, lossy as casts, out-of-bounds indexing, UTF-8 boundary slicing, unwrap on untrusted input, panic-freedom lints | `rust-integer-overflow-and-panic-freedom` |
| Resource exhaustion from untrusted input: decompression bombs, length prefixes, deep nesting, slow clients, hash flooding | `rust-dos-and-unbounded-input-defense` |
| Encryption, signing, nonces, AEAD vs ECB/CBC, cryptographic RNGs, password hashing, key derivation | `rust-cryptography-hygiene` |

### By macros, tooling, docs, and CI/CD topic

| Signal | Load |
|---|---|
| macro_rules! macros, fragment specifiers, hygiene and $crate, TT munchers, cargo expand | `rust-declarative-macros` |
| Procedural macros (derive, attribute, function-like) with syn/quote, proc-macro crate layout, span diagnostics | `rust-proc-macro-authoring` |
| build.rs scripts, rerun-if-changed directives, OUT_DIR, deterministic builds, rustc-check-cfg, rebuild loops | `rust-build-rs-hygiene` |
| [lints] tables, workspace.lints, lint priorities, #[expect] vs #[allow], clippy.toml, lint ratchet | `rust-clippy-and-lint-configuration` |
| rustdoc, intra-doc links, missing_docs, broken_intra_doc_links, docs.rs metadata, doc(hidden) | `rust-rustdoc-and-intra-doc-links` |
| GitHub Actions CI for Rust: permissions, pinned actions, caching, job matrix, MSRV jobs, untrusted PR code | `rust-github-actions-ci` |
| Cross-compilation, cargo-zigbuild, cross, musl, universal binaries, release profiles, reproducible builds | `rust-cross-compilation-and-release-builds` |
| Dockerfiles for Rust, multi-stage builds, cargo-chef, distroless/scratch, non-root runtime | `rust-docker-minimal-rust-images` |
| Changelogs, git-cliff, release-plz, cargo-release, release tags, release artifacts, publishing credentials | `rust-changelog-and-release-automation` |
| Review someone else's Rust diff or PR with a severity-ordered checklist (distinct from acting on review feedback received) | `rust-code-review-checklist` |

### By data, time, text, caching, and workflows topic

| Signal | Load |
|---|---|
| Instant vs SystemTime, elapsed time and timeouts, UTC/RFC 3339 timestamps, time zones, DST gaps and folds, injectable clocks, time-dependent flaky tests | `rust-time-and-dates` |
| Regex compiled inside a loop, LazyLock/OnceLock for compiled patterns, slicing or truncating strings by index, UTF-8 char and grapheme boundaries, ReDoS or user-supplied patterns, quadratic string building | `rust-regex-and-text-processing` |
| Workflow, protocol, or job lifecycle state; is_x flags plus Option fields that are only sometimes valid; invalid transitions or partial updates; runtime event-driven state | `rust-state-machines-and-workflows` |
| In-memory cache or memoization, unbounded HashMap cache growth, capacity/LRU eviction, TTL/TTI expiry, cache stampedes, stale cached data after writes | `rust-caching-and-memoization` |
| Transaction boundaries, isolation levels, serialization failures, idempotency keys for retried writes, lost updates, optimistic locking, N+1 queries, database handles in domain logic | `rust-database-connection-and-transactions` |

Full catalogue with one-line scopes: [references/skill-catalog.md](references/skill-catalog.md). Worked routing decisions: [references/routing-examples.md](references/routing-examples.md).

## Common Combinations (load the second only when its phase starts)

| Situation | First | Then |
|---|---|---|
| New feature requested with tests | `rust-test-driven-development` | `rust-verification-before-completion` |
| Borrow error that needs a structural redesign | `rust-borrow-checker-fixes` | `rust-safe-refactor` (only if the fix restructures modules or ownership across the crate) |
| Runtime bug fixed and ready to hand off | `rust-systematic-debugging` | `rust-verification-before-completion` or `rust-finishing-a-branch` |
| Public API replaced by a new design | `rust-deprecation-migration` | `rust-trait-design-and-coherence` or `rust-error-handling-design` if the new design is the open question |
| Reviewer asks for a clone or lifetime change | `rust-receiving-code-review` | `rust-borrow-checker-fixes` or `rust-lifetime-elision-and-bounds` only if the claim needs deeper analysis |

## Stop Rules

- Stop loading skills once the task's main deliverable has an owner skill.
- Do not load a skill just because its topic is mentioned in passing.
- If two skills conflict, follow the one that owns the deliverable and note the conflict.
- If the collection does not contain the skill, do not invent a path to it; proceed without it.

## Checklist

- [ ] Task type identified (request) and symptom recorded (error code, failure mode)
- [ ] One primary skill chosen from the routing map, or explicitly none
- [ ] At most one additional skill, and only for a distinct phase
- [ ] Only `SKILL.md` loaded unless a reference was needed
- [ ] Skill-specific permission limits respected

## References

- [references/skill-catalog.md](references/skill-catalog.md): all 105 skills (100+) in 11 categories, with scope and "do not use for" notes.
- [references/routing-examples.md](references/routing-examples.md): worked examples of routing decisions and minimal loading.
