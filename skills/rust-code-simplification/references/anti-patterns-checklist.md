# Anti-Patterns & Stop-Rules Checklist

Use this checklist before editing (Pre-Flight) and before declaring the pass done (Post-Pass).

## Pre-Flight (Before Any Edit)
- [ ] **Code already works:** Baseline `cargo test` passes (or static-only scope is explicitly acknowledged). No failing tests or known bugs are being bundled into this pass.
- [ ] **Chesterton's Fence checked:** Checked comments, callers, and `git blame` (when available) so deliberate workarounds, platform quirks, or ordering invariants are not accidentally deleted.
- [ ] **Toolchain & MSRV checked:** Verified `edition` and `rust-version` in `Cargo.toml` so newer syntax (e.g. `let ... else` >= 1.65, `is_some_and` >= 1.70) is not introduced on an older MSRV.
- [ ] **Hot-path / `unsafe` boundary checked:** Confirmed whether any target function is performance-critical or contains `unsafe`. Do **not** touch `unsafe` blocks or hot paths without explicit user go-ahead and benchmark/invariant proof.
- [ ] **Scope bounded:** Target files/functions are clearly defined; unrelated modules will not be touched.

## During Editing (One Change at a Time)
- [ ] Each edit performs one small, focused simplification.
- [ ] Unmodified tests are re-run after every edit; any failure triggers an immediate revert.
- [ ] No existing test assertions, fixtures, or expected outputs were edited or weakened.
- [ ] No `#[allow(...)]` attributes were added to silence warnings introduced by the edit.

## Post-Pass (Before Reporting Done)
- [ ] **Public contract intact:** All `pub` signatures, trait bounds, error variants/messages, panic behaviour, and observable ordering are unchanged.
- [ ] **Zero new warnings:** `cargo test` builds cleanly with no new compiler warnings.
- [ ] **Optional lint/format checked:** `cargo clippy --all-targets -- -D warnings` and `cargo fmt --check` run if installed, or explicitly reported `Not run`.
- [ ] **Net readability win:** Reviewing the whole diff confirms the result is genuinely easier to read—not golfed, not over-abstracted, and consistent with surrounding crate style.
- [ ] **Stop rule respected:** Stopped once the scoped code became clear rather than churning personal style preferences.
