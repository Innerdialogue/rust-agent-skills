# Breaking Change Catalogue

Companion to [`../SKILL.md`](../SKILL.md). "Major" below means "requires a breaking-release bump": major for `>=1.0`, minor for `0.y` (y >= 1), any bump for `0.0.z`.

## 1. Modules and items

| Change | Class | Notes |
|--------|-------|-------|
| Add public module, function, type, constant, static | Minor | Glob-import collisions possible (`use a::*` plus `use b::*`) — minor hazard |
| Remove or rename public item | Major | Keep a deprecated alias (`pub use`, `pub type`) to soften |
| Change item visibility from public to private | Major | |
| Change item visibility from private to public | Minor | |
| Move public item to another module but re-export at old path | Minor | Path must remain valid |
| Change a type alias to a different type | Major | |

## 2. Structs

| Change | Class | Notes |
|--------|-------|-------|
| Add public field to struct constructible by literal | Major | Non-breaking if `#[non_exhaustive]` or all fields private |
| Add private field | Minor | If any field is private, external literal construction is already impossible |
| Remove or rename public field | Major | |
| Change public field type | Major | |
| Change public field to private | Major | |
| Change private field to public | Minor | Usually; then future additions become breaking unless non_exhaustive |
| Add `#[non_exhaustive]` | Major | |
| Remove `#[non_exhaustive]` | Minor | |
| Tuple struct: add/remove/change fields | Major | |

## 3. Enums

| Change | Class | Notes |
|--------|-------|-------|
| Add variant to enum | Major | Non-breaking if enum is `#[non_exhaustive]` |
| Remove or rename variant | Major | |
| Add field to struct-like variant | Major | Non-breaking if the variant is `#[non_exhaustive]` |
| Change variant kind (unit/tuple/struct) | Major | |
| Change discriminant values | Major if observable (casts, FFI, serialization) | |
| Add `#[non_exhaustive]` to enum or variant | Major | |

## 4. Functions and methods

| Change | Class | Notes |
|--------|-------|-------|
| Add inherent method | Minor, hazard | Can make existing trait method calls ambiguous if names collide |
| Remove/rename method | Major | |
| Change parameter or return type | Major | Includes changing `&str` to `String` |
| Add a generic parameter | Major | Breaks turbofish and some inference; adding a defaulted generic parameter is usually minor |
| Generalize parameter type (e.g. `&String` to `impl AsRef<str>`) | Usually minor | Can change inference; verify downstream |
| Tighten generic bounds | Major | |
| Loosen generic bounds | Minor | |
| Add/remove `unsafe` on function | Major | Callers must add/remove `unsafe` blocks or the contract changes |
| Change `const`-ness (remove `const`) | Major | |
| Add `const` | Minor | |

## 5. Traits

| Change | Class | Notes |
|--------|-------|-------|
| Add required method without default | Major | Unless trait is sealed |
| Add method with default body | Minor, hazard | Ambiguity with inherent methods / other traits (E0034) |
| Remove or rename trait item | Major | |
| Change trait item signature | Major | |
| Add supertrait | Major | |
| Remove supertrait | Minor, hazard | Users may rely on the supertrait's methods through the trait |
| Tighten trait's generic bounds | Check | Fewer impls required; can break uses that relied on the bound |
| Loosen trait's generic bounds | Major | More types can implement; downstream assumptions change |
| Make trait sealed | Major | Breaks downstream impls |
| Unseal trait | Minor | |
| Make trait no longer object safe | Major if `dyn Trait` was usable | |
| Change default type parameter | Major if observable | |

## 6. Trait implementations and auto traits

| Change | Class | Notes |
|--------|-------|-------|
| Implement additional trait for existing type | Minor, hazard | New methods can create ambiguity; overlapping impls can break inference |
| Remove trait impl | Major | |
| Remove `Copy` | Major | |
| Remove `Send` / `Sync` / `Unpin` / `UnwindSafe` | Major | Often accidental via field type change |
| Add `Send` / `Sync` | Minor | |
| Change `#[derive]` set in ways that remove impls | Major | |

## 7. Features

| Change | Class | Notes |
|--------|-------|-------|
| Add additive feature | Minor | |
| Remove or rename feature | Major | Keep old name as forwarding alias |
| Make a default feature non-default | Major | Behaviour/items disappear for default users |
| Make optional dependency's implicit feature disappear (switch to `dep:`) without keeping the name | Major | Keep an explicit feature with the old name |
| Feature changes public item behaviour or types | Major | Non-additive |

## 8. Dependencies in the public API

A dependency type is public if it appears in public signatures, public fields, public trait bounds, associated types, or is `pub use`d.

| Change | Class |
|--------|-------|
| Bump public dependency across a breaking boundary (major, or `0.x` minor) | Major for your crate |
| Bump public dependency compatibly | Minor, unless it changes the type's API in observable ways |
| Replace public dependency type with your own wrapper | Major (unless done via compatible aliasing) |
| Bump private dependency | Not a SemVer issue for your API (but check MSRV) |

Detect: `cargo public-api` (optional), or grep public signatures for dependency paths; `cargo tree -i <dep>` shows dependants.

## 9. MSRV and toolchain

| Change | Class | Notes |
|--------|-------|-------|
| Raise `rust-version` | Policy | Commonly minor with changelog note; some projects reserve it for major; see `rust-msrv-management` |
| Lower `rust-version` | Minor | |
| Change edition | Minor for API | May affect MSRV; separate step |
| Raise MSRV transitively via dependency update | Policy | Same as raising MSRV |

## 10. Behaviour

| Change | Class | Notes |
|--------|-------|-------|
| Bug fix that users could rely on | Judgement | Document; usually compatible |
| Change documented behaviour or output format | Major if documented/contractual | |
| Change panic conditions to errors or vice versa | Usually major if observable | |

## 11. Tooling coverage

| Hazard | `cargo-semver-checks` | Manual check |
|--------|------------------------|--------------|
| Removed items, signature changes | Mostly covered | Confirm |
| Added enum variants / struct fields | Mostly covered | Confirm non_exhaustive status |
| Auto-trait loss | Covered for common auto traits | Compile-time assertions |
| Inherent vs trait method ambiguity | Not reliably covered | Downstream compile test |
| Behaviour changes | Not covered | Tests, changelog review |
| MSRV | Not covered | Build on MSRV toolchain |
| Feature semantics | Partially | Feature matrix |
| Public dependency major bumps | Partially | Inspect public signatures |
