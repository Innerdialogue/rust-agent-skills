# Design-It-Twice Rubric (Rust)

Your first interface sketch for a deepening candidate is rarely the best. Once the user picks a candidate from the HTML report, explore 2–4 radically different Rust interfaces before editing production code.

## 1. Frame the Problem Space

Write a brief summary before generating designs:

- **Goal & preserved behaviour:** What observable contract must stay identical?
- **Constraints:** Edition, MSRV (`rust-version`), `no_std` / `alloc`, async runtime (if any), `Send` + `Sync` requirements, feature flags, and whether the crate is published (semver sensitivity).
- **Dependencies & category:** Classify each dependency using [rust-deepening-guide.md](rust-deepening-guide.md) (in-process, local-substitutable, remote/owned port, true external).
- **Current friction sketch:** A compact snippet showing why callers currently suffer (leaked fields, call-order coupling, `RefCell`/`MutexGuard` leakage, pass-through layers).

## 2. Generate Distinct Candidate Interfaces

Explore 3 distinct designs (add a 4th when a network/external seam exists). When the host runtime supports parallel sub-agents with isolated context, you may run each lens in parallel; otherwise work through each lens sequentially in a clean section. Keep every option genuinely different—not cosmetic renamings of the same struct.

- **Lens A — Minimal surface (1–3 entry points):** Hide as much policy, validation, and ordering as possible. Favour one function or compact struct method set.
- **Lens B — Flexible / extensible:** Support configuration, builders, custom policies, or trait extension points where real future variation exists.
- **Lens C — Ergonomic default caller:** Make the 90% call site a single line, with sensible defaults and clear `Result<T, DomainError>` errors.
- **Lens D — Ports & adapters (only if remote/external dependencies exist):** Define a narrow trait seam with explicit production and test fake adapters.

For **each** design, specify:
1. **Interface:** Exact `pub` types, signatures, visibility, key invariants, call-ordering rules, error/panic modes, `Send`/`Sync` bounds, and feature gates.
2. **Caller example:** 5–10 lines showing the most common call site (and a test setup example).
3. **Hidden implementation:** What moves behind the seam (validation, parsing, locks, caches, retries, conversions).
4. **Dependency & adapter strategy:** Concrete struct vs. generic vs. `dyn Trait`; count of real adapters.
5. **Trade-offs:** Where leverage is high, where flexibility is constrained, and any semver/MSRV impact.

## 3. Comparison Rubric

Compare the designs explicitly on these Rust criteria (score `Strong` / `Mixed` / `Weak` or concise prose—do not pad with invented numeric precision):

| Criterion | Question to Answer |
|---|---|
| **Depth (leverage)** | How much behaviour does a caller exercise per method, type, and invariant they must learn? |
| **Locality** | When a rule changes or a bug is fixed, how many files/crates must be touched? |
| **Seam placement** | Does every trait/seam have ≥2 real adapters, and does the seam avoid leaking internal types or optional deps? |
| **Ownership & concurrency** | Does the interface avoid leaked `Rc<RefCell<_>>`, `Ref`, `MutexGuard`, unnecessary `.clone()`, and locks across `.await`? |
| **Error & panic contract** | Are recoverable failures typed `Result<_, DomainError>` with no hidden caller-side panic preconditions? |
| **Semver & migration cost** | How small is the diff at call sites? Can it ship behind a non-breaking addition or deprecation if externally consumed? |
| **Feature & MSRV compatibility** | Are all Cargo features additive, and does the interface work on the project's pinned toolchain/MSRV? |

## 4. Make an Opinionated Recommendation

End with:
- **Recommended design** (or a named hybrid, clearly stating which parts came from which lens).
- **Why it beats the alternatives** in 2–4 crisp sentences grounded in depth, locality, and Rust ergonomics.
- **Migration path:** Smallest incremental step sequence preserving behaviour and existing tests until replaced at the new interface.
