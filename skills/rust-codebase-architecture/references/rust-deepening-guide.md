# Rust Deepening Guide

How to deepen a cluster of shallow or leaky Rust modules safely without introducing speculative abstraction. Uses the shared vocabulary: **module**, **interface**, **implementation**, **depth**, **shallow**, **seam**, **adapter**, **leverage**, **locality**.

## 1. Classify Dependencies Across the Seam

Before proposing a module shape, classify what the cluster depends on. That determines where the seam belongs and how tests run against it.

| Category | Rust Examples | Deepening Strategy | Testing Strategy |
|---|---|---|---|
| **In-process** | Parsing, pricing, validation, state machines, pure transforms, owned `HashMap`/`Vec` state | Merge shallow modules directly; keep helpers private inside one `mod` or crate. No trait adapter needed. | Test directly through the deepened public function or struct methods. |
| **Local-substitutable** | Filesystem (`std::fs`), SQLite, temp sockets, clocks | Keep the seam internal (e.g. `pub(crate)` or private path/config argument). | Exercise against `tempfile::tempdir()`, in-memory SQLite, or loopback listeners inside tests. |
| **Remote / owned (ports & adapters)** | Internal HTTP/gRPC service, message queue, storage service you own | Deep module owns orchestration, retries, and invariants; inject transport as a trait port. | Production adapter (`HttpClient`) + in-memory fake adapter (`FakeClient`) justify the trait. |
| **True external (mock/fake)** | Third-party payment, email, cloud SDK | Isolate the third-party wire format behind a minimal trait seam owned by the deep module. | Inject a deterministic fake implementing the narrow domain trait, not the vendor SDK's full surface. |

## 2. Rust Seam Discipline

### One Adapter vs. Two Adapters
- **One adapter = hypothetical seam.** If `pub trait FooStore` only ever has `PostgresFooStore` and tests just pass a fake that duplicates SQL logic poorly, consider whether the seam actually pays for itself.
- **Two adapters = real seam.** An interface that genuinely varies (e.g. production HTTP + in-memory test fake, or CLI + server) earns a trait.

### Static Generics vs. `dyn Trait` vs. Concrete Struct
- Prefer **concrete structs/functions** for in-process modules.
- Prefer **private or `pub(crate)` generic bounds** (`fn run<C: Clock>(...)`) when the seam is internal and compile-time dispatch fits.
- Prefer **object-safe `dyn Trait`** at crate seams only when callers need heterogeneous collections, runtime swapping, or compile-time decoupling across large crates (note the cost: `async fn` in traits isn't object-safe without boxing/adapters, and `Send + Sync` bounds become part of the interface).
- Use the **sealed trait pattern** when a public trait is meant for caller consumption/bounds but not external implementation.

### Visibility Narrowing Ladder
Default to the tightest visibility that preserves the real seam:
1. Private (`fn`, `struct`, `mod`) — internal implementation detail.
2. `pub(super)` — shared only with the parent module.
3. `pub(crate)` — shared internally across one crate (good for internal seams used by unit tests).
4. `pub` (ideally curated via `pub use` at the crate root) — true external interface.

Avoid `pub mod internal;` or `pub use some_dep::RawType;` when callers should only see the domain result.

### Internal Seams vs. External Seams
A deep module can still contain small, clean private modules internally:
- Keep internal parsing, formatting, and calculation cohesive inside private submodules.
- Expose only the top-level entry point(s) callers need.
- Never widen an internal seam to `pub` solely so an integration test can poke inside it.

## 3. Containing Interior Mutability & Locks

In Rust, leaked `Rc<RefCell<_>>`, `Arc<Mutex<_>>`, or guard return types break **locality**: every caller inherits runtime borrow-panic or deadlock invariants.

- **Single-owner state:** Prefer `&self` and `&mut self` on an owned struct over `Rc<RefCell<_>>`. Let the borrow checker enforce exclusivity at compile time instead of panicking at runtime.
- **Never return `Ref<'_, T>`, `RefMut<'_, T>`, or `MutexGuard<'_, T>` across a public seam** unless the caller genuinely needs zero-copy scoped locking and the contract explicitly justifies it. Prefer:
  1. Returning an owned snapshot or small `Copy` value (`Option<SessionSnapshot>`),
  2. Returning an immutable borrow `&T` tied to `&self` (when no interior mutability is used), or
  3. Accepting a closure (`with_entry<R>(&self, id: &str, f: impl FnOnce(&Entry) -> R) -> Option<R>`) that drops the guard before returning (avoiding holding guards across external calls or `.await`).
- **Async lock safety:** Acquire `std::sync::Mutex` only for short, synchronous critical sections and drop the guard before any `.await`. Never let callers coordinate lock acquisition order across two modules.
- **Clone check:** Do not hide a poor seam by blindly cloning large graphs. Return a focused projection/summary struct whose size and semantics match what callers actually need.

## 4. Handling Crate Splits & Cargo Features

- **When to merge or collapse crates:** If crate `A` and crate `B` always change in the same commit, have no independent downstream consumer, and add only re-export glue or duplicate conversions, they may be a single deep crate with internal modules.
- **Keep Cargo features additive:** Enabling a feature should only *add* capability or optional impls—never remove a public method, tighten an error type, or silently invert rounding/validation defaults.
- **Don't leak optional dependency types:** Convert optional-dep errors/types into the module's own error/domain types so callers don't break when another workspace member enables the feature via feature unification.

## 5. Testing Strategy: Replace, Don't Layer

- **The interface is the test surface.** Callers and tests cross the same seam.
- **Replace redundant shallow tests:** Once interface-level tests verify all observable behaviours (including edge cases and error paths), remove old unit tests that only tested deleted pass-through wrappers or private struct layouts.
- **Behaviour over implementation:** If a test breaks when private submodules are reorganised without changing observable results, that test was reaching past the interface.
- **Preserve invariants during refactor:** Before deleting or changing any existing test, verify the exact assertions it made are covered by tests at the new deepened interface. Never weaken assertions or change expected outputs to force a green run.
