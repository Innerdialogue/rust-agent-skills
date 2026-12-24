---
name: rust-declarative-macros
description: "Use when writing, reviewing, or debugging Rust macro_rules! macros — deciding whether a macro is needed at all, choosing fragment specifiers (expr, expr_2021, ident, ty, path, tt, vis, meta, literal), handling macro hygiene and $crate / ::core:: paths for exported macros (including no_std), supporting trailing commas, building internal helper rules and TT munchers, and inspecting expansions with cargo-expand or rustc -Zunpretty=expanded."
---

# Rust Declarative Macros

## Overview

`macro_rules!` macros are pattern matchers over token trees. They are the right tool when you need syntax that functions cannot express: a variable number of arguments, repetition, capturing identifiers, or generating items. They are the wrong tool when a function, generic, or trait does the job, because macros cost readability, error quality, rust-analyzer support, and compile time.

This skill covers writing exported macros that resolve correctly in any caller, choosing fragment specifiers deliberately (including the edition 2024 `expr` change), and inspecting what a macro actually expands to.

For procedural macros (`syn`/`quote`, derive macros), see `rust-proc-macro-authoring`.

## When to Use (and When Not To)

**Use when:**

- Authoring or reviewing a `macro_rules!` macro, especially one exported from a library.
- A macro fails only in downstream crates, under `no_std`, or after renaming the dependency.
- Migrating a crate to edition 2024 and macros that accept expressions start failing.
- Debugging confusing errors reported inside a macro expansion.

**When NOT to use:**

- The syntax needs parsing beyond token patterns (attributes with complex grammars, custom DSLs with type analysis): use a proc macro.
- A function or generic would do: write the function.

## Core Rules

1. **Prefer functions, generics, and traits.** Reach for a macro only if you need one of: variadic arguments, repetition, item/impl generation, capturing caller tokens, or lazy evaluation of arguments.
2. **Export macros with `#[macro_export]`** and document them like public functions. `#[macro_export]` places the macro at the crate root regardless of the module it is defined in.
3. **Refer to your own crate's items through `$crate::`** inside exported macros. Callers may rename your crate or not import it by name.
4. **Refer to standard library items through absolute paths**: `::core::`, `::std::`, `::alloc::`. A caller may have a local module or crate named `std` or `core`. Prefer `::core::` in crates that support `no_std`.
5. **Do not rely on hygiene for items or paths.** `macro_rules!` hygiene covers local variables and labels, not item names, types, or paths resolved at the call site.
6. **Pick the narrowest fragment specifier that accepts valid input.** `expr` and `ty` give better errors than `tt`; `tt` is for muncher internals.
7. **Accept trailing commas** with `$(,)?` (or `$(,)?` after the repeated group) unless there is a reason not to.
8. **Hide internal helper macros** with `#[doc(hidden)]` and namespace their rules with a leading `@` token so users cannot call them by accident.
9. **Match editions deliberately.** In edition 2024, `expr` matches 2024 expressions and `expr_2021` matches the 2021 grammar; fragments passed to other macros must respect follow-set rules.
10. **Look at the expansion** before guessing. Use `cargo expand` or nightly `rustc -Zunpretty=expanded`.

## Workflow

### Phase 1: Decide whether a macro is needed

| Need | Use |
|------|-----|
| Same logic for many types | Generic function or trait |
| Optional / named configuration | Builder or options struct |
| Implement a trait for many types | Generic impl, or a small macro if impls differ syntactically |
| Variable number of arguments | Macro (e.g. `vec!`, `format!`) |
| Generate items, impls, or tests | Macro |
| Evaluate an argument only on some path | Macro (laziness) or closure |

**Before: macro where a generic function suffices**

```rust
macro_rules! max_of {
    ($a:expr, $b:expr) => {
        if $a > $b { $a } else { $b }
    };
}

fn main() {
    assert_eq!(max_of!(3, 7), 7);
}
```

**After: a function keeps types, docs, and errors clear**

```rust
pub fn max_of<T: PartialOrd>(a: T, b: T) -> T {
    if a > b { a } else { b }
}
```

### Phase 2: Write the public macro with correct paths

**Before: breaks in downstream crates**

```rust
#[macro_export]
macro_rules! log_event {
    ($msg:expr) => {
        // Fails if the caller renamed this crate, or has its own module named std.
        crate::events::record(std::format!("[event] {}", $msg))
    };
}
```

**After: definition-site crate path and absolute std path**

```rust
pub mod events {
    pub fn record(line: String) {
        println!("{line}");
    }
}

#[macro_export]
macro_rules! log_event {
    ($msg:expr $(,)?) => {
        $crate::events::record(::std::format!("[event] {}", $msg))
    };
}

fn main() {
    log_event!("started");
    log_event!("started",);
}
```

For `no_std` crates use `::core::` (and `::alloc::format!` only if `alloc` is available). `$crate` resolves to `::your_crate` in downstream crates and to `crate` inside the defining crate.

If generated code must call another macro from your crate, export that helper too (`#[macro_export]` + `#[doc(hidden)]`) and call it as `$crate::helper!`.

### Phase 3: Understand hygiene limits

Local variables introduced by a macro do not collide with caller variables:

```rust
macro_rules! swap_via_temp {
    ($a:expr, $b:expr) => {{
        let tmp = $a;
        $a = $b;
        $b = tmp;
    }};
}

fn main() {
    // The caller's "tmp" is a different binding from the macro's "tmp".
    let (mut tmp, mut other) = (1, 2);
    swap_via_temp!(tmp, other);
    assert_eq!((tmp, other), (2, 1));
}
```

Items and paths are not hygienic. If a macro defines a function or type with a fixed name, callers can see and collide with it; if it uses an unqualified path like `Vec`, the caller's imports decide what it means. Generate unique names only when unavoidable, qualify paths, and keep generated items in `#[doc(hidden)]` modules or behind `$crate`.

### Phase 4: Choose fragment specifiers

| Specifier | Matches | Use for |
|-----------|---------|---------|
| `expr` | An expression (edition-dependent grammar) | Values passed to code |
| `expr_2021` | An expression with the edition 2021 grammar | Edition 2024 macros that must accept 2021-style expressions, or forward to macros expecting them |
| `ident` | An identifier or keyword | Names to define or refer to |
| `ty` | A type | Type positions |
| `path` | A path such as `a::b::C` | Paths; stricter than `ty` |
| `literal` | A literal such as `1`, `"x"`, `true` | Constant inputs |
| `vis` | A visibility (`pub`, `pub(crate)`, or empty) | Generated items |
| `meta` | Attribute contents such as `derive(Debug)` or `doc = "x"` | Attribute forwarding |
| `block` | A braced block | Bodies |
| `stmt` | A statement | Statement lists |
| `pat` / `pat_param` | Patterns | Match-like macros |
| `lifetime` | A lifetime | Lifetime parameters |
| `tt` | A single token tree | Munchers and loose forwarding |

Edition 2024 notes:

- `expr` in edition 2024 accepts `const { ... }` blocks and does not accept `_` as an expression; `expr_2021` keeps the 2021 behaviour. A macro defined in a 2021 crate keeps 2021 fragment behaviour even when used from a 2024 crate, because fragment parsing follows the edition of the macro's definition.
- If a macro captures `$e:expr` and passes it to another macro that expects a 2021 expression, consider `$e:expr_2021`.

Follow-set restrictions: after `expr`, `stmt`, `pat`, `ty`, and `path` fragments only certain tokens may appear in the matcher (for `expr`: `=>`, `,`, and `;`). After `pat_param`, more tokens are allowed. If the compiler reports "`X` is not allowed after `expr` fragments", restructure the matcher rather than switching to `tt` blindly.

### Phase 5: Support repetition and trailing commas

```rust
#[macro_export]
macro_rules! string_map {
    // Separate empty rule keeps `map` from being an unused `mut` warning.
    () => {{ ::std::collections::BTreeMap::<String, String>::new() }};
    ($($key:expr => $value:expr),+ $(,)?) => {{
        let mut map = ::std::collections::BTreeMap::new();
        $( map.insert($key.to_string(), $value.to_string()); )+
        map
    }};
}

fn main() {
    let m = string_map! {
        "a" => 1,
        "b" => 2, // trailing comma accepted
    };
    assert_eq!(m.len(), 2);
    let empty: ::std::collections::BTreeMap<String, String> = string_map! {};
    assert!(empty.is_empty());
}
```

Repetition operators: `*` zero or more, `+` one or more, `?` zero or one (no separator allowed after `?`).

### Phase 6: Internal helpers and TT munchers

Use an `@`-prefixed first token to mark internal rules, and hide helpers from docs.

```rust
#[doc(hidden)]
#[macro_export]
macro_rules! __count_idents {
    // Internal entry: accumulator starts at 0.
    (@acc [$($name:ident)*] $count:expr) => { $count };
    (@acc [$($name:ident)*] $count:expr, $head:ident $(, $tail:ident)* $(,)?) => {
        $crate::__count_idents!(@acc [$($name)* $head] $count + 1 $(, $tail)*)
    };
}

#[macro_export]
macro_rules! count_idents {
    ($($name:ident),* $(,)?) => {
        $crate::__count_idents!(@acc [] 0 $(, $name)*)
    };
}

fn main() {
    assert_eq!(count_idents!(a, b, c), 3);
    assert_eq!(count_idents!(), 0);
}
```

Prefer plain repetition over munchers when repetition suffices: munchers recurse per token and hit the recursion limit (`#![recursion_limit = "..."]`) on large inputs.

### Phase 7: Improve errors

- Use `compile_error!("message")` in a fallback rule to explain invalid input.
- Keep matchers specific so errors point at the user's token, not at the macro body.
- Add `#[macro_export]` macros to crate docs with an example.

```rust
macro_rules! pair {
    ($a:expr, $b:expr $(,)?) => { ($a, $b) };
    ($($other:tt)*) => {
        compile_error!("pair! expects exactly two comma-separated expressions")
    };
}

fn main() {
    let p = pair!(1, 2);
    assert_eq!(p, (1, 2));
}
```

### Phase 8: Inspect and test expansions

```sh
# Stable, via the cargo-expand tool (install with: cargo install cargo-expand)
cargo expand --lib
cargo expand path::to::module

# Nightly, no extra tool
cargo +nightly rustc --profile=check -- -Zunpretty=expanded
```

Test macros with:

- Unit tests that exercise each rule, trailing commas, and empty input.
- Doctests in the macro's docs.
- Compile-fail tests (`trybuild`) for macros that must reject input, checking error messages.

## Common Anti-patterns

| Anti-pattern | Why it hurts | Do instead |
|--------------|--------------|------------|
| Macro wrapping a simple function | Worse errors, no IDE help | Write the function |
| `crate::item` in an exported macro | Fails downstream | `$crate::item` |
| Unqualified `std::`/`Vec`/`format!` relying on caller scope | Caller imports change meaning | `::std::`, `::core::`, `::std::vec::Vec` |
| Using `tt` for everything | Poor diagnostics | Specific fragments |
| Forgetting trailing commas | Annoying for users, noisy diffs | `$(,)?` |
| Public helper macros without `#[doc(hidden)]` | Pollute public API and docs | Hide and `@`-prefix internal rules |
| Deep TT munchers for long lists | Recursion limit errors | Repetition operators |
| Macro defining fixed-name items in caller scope | Name collisions | Qualify, hide, or avoid generating visible items |
| Guessing expansion bugs from source | Wasted time | `cargo expand` |

## Stop Rules

Stop and report (or ask) when:

- The macro would need semantic analysis (type information, attribute resolution across crates): a proc macro is likely required; confirm the approach.
- Exported macro changes alter accepted syntax or expansion behaviour for downstream users: treat as a potential breaking change and flag it.
- Expansion inspection tools are unavailable (no `cargo-expand`, no nightly): say the expansion was `Not run` and reason from the source.
- The crate's edition or MSRV is unknown and affects fragment choice (`expr_2021`, `vis`, edition 2024 grammar).

## References

- [`references/fragment-specifiers-and-hygiene.md`](references/fragment-specifiers-and-hygiene.md) — fragment specifier table, follow-set rules, edition 2024 `expr` notes, hygiene boundaries, repetition syntax.
- [`references/macro-debugging-and-testing.md`](references/macro-debugging-and-testing.md) — expansion commands, common expansion errors and fixes, TT muncher and internal-rule patterns, macro test checklist.
