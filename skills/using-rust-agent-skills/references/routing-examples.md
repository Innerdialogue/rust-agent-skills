# Routing Examples

Each example shows the signal, the decision, and what was deliberately not loaded.

## 1. Pasted borrow error

Signal: `error[E0502]: cannot borrow 'v' as mutable because it is also borrowed as immutable`.

Decision: load `rust-borrow-checker-fixes`. Open its error-code reference only for `E0502`.

Not loaded: `rust-systematic-debugging` (the code does not compile, so this is not a runtime bug).

## 2. "The parser test fails about one run in five"

Signal: runtime, flaky test.

Decision: load `rust-systematic-debugging`. After the fix, load `rust-verification-before-completion` for the final evidence.

Not loaded: any language-design skill, unless the root cause turns out to be a design issue such as a lock held across `.await`; then add `rust-interior-mutability`.

## 3. "Reviewer says to add 'static everywhere"

Signal: review feedback about lifetimes.

Decision: load `rust-receiving-code-review` to classify and verify the comment. If evaluating the claim needs lifetime detail, add `rust-lifetime-elision-and-bounds`.

Not loaded: `rust-borrow-checker-fixes` unless the code actually fails to compile.

## 4. "Design an error type for my library crate"

Signal: API design question.

Decision: load `rust-error-handling-design`.

Not loaded: `rust-deprecation-migration`, unless existing public error types must stay compatible.

## 5. "Make this hot loop faster"

Signal: performance request.

Decision: load `rust-performance-optimization`. If the fix involves replacing clones with `Cow`, its own references usually suffice; add `rust-smart-pointers-and-cow` only if the ownership design is genuinely open.

## 6. "Is this branch ready to merge?"

Signal: handoff question.

Decision: load `rust-finishing-a-branch`. It already includes a pre-handoff Cargo gate.

## 7. "Rename this local variable"

Signal: trivial edit.

Decision: load no skill.

## 8. Trait implementation rejected

Signal: `error[E0119]: conflicting implementations of trait`.

Decision: load `rust-trait-design-and-coherence`.

Not loaded: `rust-generics-and-associated-types`, unless the conflict comes from choosing type parameters instead of associated types, in which case it becomes the second skill.
