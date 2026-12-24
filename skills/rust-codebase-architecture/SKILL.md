---
name: rust-codebase-architecture
description: Use this when auditing an existing Rust crate or workspace for shallow or leaky module and crate seams, generating a standalone HTML deepening report with before/after diagrams, and refactoring a user-selected candidate while preserving behaviour.
---

# Rust Codebase Architecture

Audit an **existing** Rust crate or workspace for structural friction, propose **deepening opportunities** (turning shallow, leaky modules or crate splits into deep ones with small interfaces), present them in a standalone HTML report, and refactor whichever candidate the user selects while preserving observable behaviour.

## When to Use (and When Not To)

- **Use this skill** when the user wants to improve the architecture of an existing Rust codebase: tangled modules or crates, over-exposed `pub` items, leaked `Rc<RefCell<_>>` or lock guards, pass-through wrapper traits/layers, feature-flag sprawl, or high-churn areas that are hard to change or test.
- **Do not use this skill** for:
  - Designing a brand-new greenfield Rust project from scratch (use a project-scaffolding or design guide instead).
  - Read-only diff or pull-request review (use a code-review skill instead).
  - Fixing a specific compiler error, borrow-checker failure, or failing test (use a debugging or compiler-fix skill instead).

## Vocabulary

Use these terms consistently across diagnosis, reports, and refactor proposals:

| Term | Rust Meaning |
|---|---|
| **Module** | Any unit with an interface and an implementation: a function, struct, `mod`, crate, or workspace slice. |
| **Interface** | Everything a caller must know to use the module correctly: `pub` signatures and visibility, invariants, call-ordering rules, error/panic modes, `Send`/`Sync` bounds, lock/borrow expectations, and Cargo feature requirements. |
| **Implementation** | Private code inside the module that delivers the behaviour. |
| **Depth** | Leverage per unit of interface a caller or test must learn. **Deep** = small interface hiding substantial complexity; **shallow** = interface nearly as wide as the implementation. |
| **Seam** | The location where behaviour can be swapped without editing callers, i.e. where the module's interface lives. |
| **Adapter** | A concrete implementation satisfying a seam (e.g. an HTTP client or an in-memory fake implementing an internal or public trait). |
| **Leverage** | Capability callers gain per unit of interface learned (one implementation serving many call sites and tests). |
| **Locality** | How tightly change, bugs, invariants, and verification concentrate inside one module instead of leaking across callers. |

Avoid drifting into vague substitutes like *component*, *service*, *cleaner code*, or *easier to maintain*.

## Workflow

Stay **read-only** through Phases 1–4. Do not edit source files, propose final public signatures before the user picks a candidate, or run mutating commands until Phase 5.

### Phase 1: Hot-Spot Discovery

Focus effort where future changes are most likely to pay back.

1. **Take an explicit scope if given.** If the user named a crate, module, or pain point, start there and skip repo-wide scanning.
2. **Otherwise inspect git history** (when in a git repo) to locate high-churn areas and co-changing files/crates:
   - Recent commits: `git log --oneline -n 60`
   - Most frequently touched Rust files: `git log --format= --name-only -n 120 -- '*.rs' 'Cargo.toml' | grep -v '^$' | sort | uniq -c | sort -rn | head -n 25`
   - Co-change pairs (spot tangled modules/crates that always change together) across recent commits.
   - *No-git or shallow-history fallback:* inspect `Cargo.toml` workspace members and ask the user which crate or workflow hurts most before scanning broadly.
3. **Read local context first:** `Cargo.toml` (edition, MSRV `rust-version`, workspace members, features, default features), `rust-toolchain.toml` if present, any `GLOSSARY.md` / domain notes, and any relevant ADRs (`docs/adr/`). Don't re-litigate settled ADRs unless real churn friction justifies reopening one.

### Phase 2: Shallow & Leaky Module Diagnosis

Inspect the hot-spot modules and crate seams with [references/rust-boundary-checklist.md](references/rust-boundary-checklist.md). Look specifically for:

1. **Over-exposed `pub` surface & leaked internals:** `pub` structs with raw fields, `pub use` re-exports dumping internal helpers, or items that only need `pub(crate)`, `pub(super)`, or private visibility.
2. **Interior-mutability & lock/state leakage:** `Rc<RefCell<_>>`, `Arc<Mutex<_>>`, or `RwLock` exposed in public fields or return types (`Ref<'_, T>`, `MutexGuard<'_, T>`), lock guards held across `.await`, or callers forced to coordinate borrow/lock order to avoid runtime panics or deadlocks.
3. **Pass-through wrapper modules, structs, and traits:** thin `mod` layers, single-field wrappers, or single-implementation traits that forward calls without hiding invariants, allocations, error translation, or policy.
4. **Tangled crate/workspace layout & feature-flag sprawl:** crates split before there is independent reuse or compile-time payoff, dependency cycles (including dev-dependency cycles or duplicate major versions), non-additive Cargo features (enabling a feature removes/breaks existing API or changes default behaviour), or optional dependency types leaking into public signatures.
5. **Misplaced testability seams:** pure helpers extracted solely for unit testing while bugs hide in the un-tested orchestration between them (low locality).

Run targeted read-only Cargo inspection when authorised:
- `cargo metadata --no-deps --format-version 1`
- `cargo tree --workspace --duplicates`
- `cargo tree -p <crate> -e features`

### Phase 3: Deletion Test & Design-It-Twice Seams

Before recommending any refactor, pressure-test each candidate using [references/rust-deepening-guide.md](references/rust-deepening-guide.md):

1. **Deletion test:** Imagine deleting the module, wrapper, trait, or crate split.
   - If complexity **concentrates** into one clearer place (or disappears because it was pure forwarding), keep it as a deepening candidate.
   - If complexity **reappears across N callers**, the module is earning its keep.
2. **Classify dependencies across each candidate's seam:**
   - **In-process:** pure logic, owned in-memory state, no I/O → deepen directly and test the interface with no trait adapter.
   - **Local-substitutable:** temp dir, SQLite in-memory, loopback socket → keep the seam internal and test with the local stand-in.
   - **Remote/owned (ports & adapters):** own service/IPC/storage behind a trait seam → justify a trait only when at least two adapters exist (production + test fake/in-memory).
   - **True external (mock/fake):** third-party HTTP/cloud SDK → inject a focused trait port behind the deep module.
3. **One adapter = hypothetical seam; two adapters = real seam.** Flag speculative single-impl traits and unnecessary `dyn Trait` boxing.
4. **Rate each candidate:**
   - **`Strong`:** high churn or active bug/panic risk; clear deletion-test win; small, behaviour-preserving seam.
   - **`Worth exploring`:** plausible locality/leverage win, but depends on caller ergonomics, MSRV, or public-API stability trade-offs.
   - **`Speculative`:** lower churn, indirect payoff, or conflicts with an active ADR/external consumer contract.

Note: **Do not prescribe final Rust signatures in Phase 4 yet.** Save interface exploration for Phase 5 after the user chooses a candidate.

### Phase 4: Standalone HTML Architecture Report

Write a single, self-contained HTML file to the **OS temp directory** (never inside the repository) using [references/html-report-spec.md](references/html-report-spec.md):

- Resolve the temp directory from `$TMPDIR`, falling back to `/tmp` (or `%TEMP%` on Windows).
- Filename pattern: `<tmp>/rust-arch-review-<repo-or-crate>-<timestamp>.html` so each run writes a fresh file.
- Use inline CSS and inline SVG diagrams by default so the report opens cleanly offline with no required CDN (optional Mermaid block pattern is included in the spec if the viewer prefers it).
- Include:
  - Header with crate/workspace name, date, toolchain/scope note, and compact legend.
  - One card per candidate: title, strength badge (`Strong` / `Worth exploring` / `Speculative`), dependency category tag, affected files/crates, side-by-side **before/after** diagram, one-sentence problem, one-sentence deepening move, short glossary-grounded wins bullets, and an amber ADR conflict callout only when load-bearing.
  - A **Top recommendation** card pointing to the single candidate to tackle first and why.
- Tell the user the exact file path (and open it only if the environment supports it and the user expects it). Then ask which candidate they want to explore.

### Phase 5: Interactive Refactor & Verification

Once the user picks a candidate:

1. **Explore the interface ("design it twice")** using [references/design-it-twice-rubric.md](references/design-it-twice-rubric.md). Frame constraints (ownership, error type, `Send`/`Sync`, MSRV, edition, features, semver), compare 2–4 radically different interfaces (sequentially, or via parallel helpers when the host supports it), and recommend one clearly.
2. **Confirm scope before breaking changes.** Stop and ask before:
   - Breaking a public API of a published or externally consumed crate.
   - Adding a new Cargo dependency or upgrading the toolchain/MSRV.
   - Changing or removing Cargo features.
   - Touching files outside the authorised path or reopening an ADR.
3. **Update glossary/ADR only with user agreement.** If a new domain term crystallizes or the user rejects a candidate for a non-obvious architectural reason, offer to record it in `GLOSSARY.md` or `docs/adr/`.
4. **Refactor incrementally, keeping behaviour identical.**
   - Prefer narrowing visibility (`pub` → `pub(crate)` / private), encapsulating interior mutability/locks behind owned methods or scoped closures, collapsing pass-through layers, and making Cargo features additive.
   - **Replace, don't layer tests:** once interface-level tests cover the observable behaviour, delete redundant unit tests that only poked at removed shallow internals. Never weaken assertions to make tests pass.
5. **Verify honestly and report exact commands and outcomes (`Passed`, `Failed`, or `Not run`):**
   - `cargo metadata --no-deps --format-version 1` (workspace structure & package graph)
   - `cargo tree -p <crate> --depth 2` (and `--duplicates` / `-e features` when dependencies or features changed)
   - `cargo public-api -p <crate>` (**optional:** requires `cargo-public-api` and a nightly toolchain with rustdoc JSON; mark `Not run` if unavailable)
   - `cargo clippy -p <crate> --all-targets` (respect project features; mark `Not run` if `clippy` is not installed)
   - `cargo test -p <crate>` (targeted tests first; add `--no-default-features` and specific `--features <f>` checks when feature gates changed; broaden across affected workspace members when a shared crate or public interface changed)
   - Separate compilation checks (`cargo check`) from behavioural verification (`cargo test`).

## Anti-Patterns

- Scanning an entire monorepo when git history or the user already narrowed the scope.
- Introducing a new `trait` port for a single concrete implementation with no second adapter planned.
- Returning `Ref<'_, T>`, `RefMut<'_, T>`, or `MutexGuard<'_, T>` across a public seam just to avoid designing a result type.
- Keeping `pub` on internal fields/helpers solely so integration tests can inspect private state.
- Silencing borrow/lock/deadlock design issues with `.clone()`, `Rc<RefCell<_>>`, or `#[allow(...)]`.
- Turning a non-additive Cargo feature refactor into an unrequested `--all-features` build explosion.
- Leaving generated HTML reports, scratch scripts, or `target/` artifacts inside the user's repo.
- Writing to remotes, opening PRs, pushing commits, or adding CI/licences without explicit authorisation.

## References

- [references/rust-deepening-guide.md](references/rust-deepening-guide.md) — Dependency categories, seam discipline, interior-mutability containment, and replace-don't-layer testing in Rust.
- [references/design-it-twice-rubric.md](references/design-it-twice-rubric.md) — Comparing alternative Rust interfaces on depth, locality, ownership ergonomics, and semver impact.
- [references/html-report-spec.md](references/html-report-spec.md) — Offline-safe standalone HTML report scaffold and SVG/Mermaid diagram patterns.
- [references/rust-boundary-checklist.md](references/rust-boundary-checklist.md) — Rust-specific visibility, interior-mutability, crate/feature, and verification command checklist.

## Portability Note

This skill requires no specific assistant runtime, plugins, or MCP connectors—only read access to the authorised Rust project, optional git history for hot-spot discovery, and `cargo` (with optional `clippy` and `cargo-public-api`) for verification. Run `cargo` only on code the user has authorised in an appropriate environment; otherwise inspect statically and provide commands marked `Not run`.

## Attribution

Adapted from [mattpocock/skills](https://github.com/mattpocock/skills) (MIT licence, Copyright (c) 2026 Matt Pocock): `skills/engineering/improve-codebase-architecture` and `skills/engineering/codebase-design`. The Rust-specific guidance, references, and fixtures were written for this skill.
