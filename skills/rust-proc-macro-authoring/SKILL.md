---
name: rust-proc-macro-authoring
description: "Use when writing or reviewing Rust procedural macros (derive, attribute, or function-like) with syn v2, quote, and proc-macro2 — splitting code into a foo-macros proc-macro crate plus a foo facade crate, keeping syn features minimal, emitting span-preserving diagnostics with syn::Error instead of panicking on user input, declaring helper attributes, handling generics with split_for_impl, resolving crate paths hygienically, and testing expansions and compile-fail diagnostics with trybuild."
---

# Rust Proc Macro Authoring

## Overview

Procedural macros are compiler plugins: functions from `TokenStream` to `TokenStream` compiled into a separate `proc-macro` crate and loaded by `rustc`. A panic inside one becomes a compiler error at the call site with a poor message, and a hard-coded crate path breaks when users rename the dependency. Good proc macros are split into the right crates, parse with minimal `syn` features, report errors with spans, and are tested for both successful expansions and diagnostics.

For `macro_rules!` macros, see `rust-declarative-macros`. For compile-fail testing in general, see `rust-compile-fail-tests`.

## When to Use (and When Not To)

**Use when:**

- Implementing or reviewing a `#[derive(...)]`, attribute (`#[route(...)]`), or function-like (`sql!(...)`) proc macro.
- A macro panics on invalid input, reports errors at the wrong location, or breaks when the dependency is renamed.
- Proc-macro compile times or dependency bloat (`syn` with `full`) are a concern.
- Setting up `trybuild` tests for macro output and diagnostics.

**When NOT to use:**

- `macro_rules!` can express the syntax: it is simpler, faster to compile, and needs no extra crate.
- The task is only debugging a macro from a dependency: inspect expansions first.

## Core Rules

1. **Put proc macros in their own crate** with `[lib] proc-macro = true`. A proc-macro crate can export only proc macros.
2. **Expose macros through a facade crate** (`foo`) that re-exports from `foo-macros`, usually behind a feature, and hosts or re-exports runtime traits the expansion needs.
3. **Enable only the `syn` features you need** (`derive`, `parsing`, `printing`, `clone-impls`, `proc-macro`, `full`, `extra-traits`, `visit`) to keep compile times down.
4. **Never `panic!`, `unwrap()`, or `expect()` on user input.** Return `syn::Error` converted with `to_compile_error()` so the error carries the user's span.
5. **Attach errors to the offending token** with `syn::Error::new_spanned(&node, "message")`; combine multiple errors with `error.combine(other)` and emit them together.
6. **Declare helper attributes** in `#[proc_macro_derive(Name, attributes(helper))]`; undeclared attributes used by the derive are rejected by the compiler.
7. **Handle generics with `generics.split_for_impl()`** to get impl generics, type generics, and where clause.
8. **Do not hard-code `::foo::`** in expansions for crates users may rename. Resolve the path at expansion time (facade re-exports, a `crate = "..."` helper attribute, or a crate-path lookup helper).
9. **Keep expansions small and hygienic**: call fully qualified paths, use unique local names, generate `#[automatically_derived]` where appropriate, and put shared logic in runtime crates, not in generated code.
10. **Test with `trybuild`**: pass cases (`t.pass`) and compile-fail cases with committed `.stderr` (`t.compile_fail`).

## Workflow

### Phase 1: Choose the macro kind

| Kind | Declaration | Input |
|------|-------------|-------|
| Derive | `#[proc_macro_derive(Name)]` | The annotated item; output is appended next to it |
| Attribute | `#[proc_macro_attribute]` | Attribute arguments + annotated item; output replaces the item |
| Function-like | `#[proc_macro]` | Tokens inside `name!(...)`; output replaces the invocation |

### Phase 2: Lay out the crates

```text
foo-workspace/
├── foo/              # facade: re-exports macros, defines runtime traits
│   └── src/lib.rs
├── foo-macros/       # proc-macro crate: parsing + code generation
│   └── src/lib.rs
└── foo-core/         # optional: runtime types shared by facade and generated code
```

```toml
# foo-macros/Cargo.toml
[package]
name = "foo-macros"
version = "0.1.0"
edition = "2021"

[lib]
proc-macro = true

[dependencies]
syn = { version = "2", default-features = false, features = ["derive", "parsing", "printing", "clone-impls", "proc-macro"] }
quote = "1"
proc-macro2 = "1"
```

```toml
# foo/Cargo.toml
[package]
name = "foo"
version = "0.1.0"
edition = "2021"

[features]
default = ["derive"]
derive = ["dep:foo-macros"]

[dependencies]
foo-macros = { version = "0.1", path = "../foo-macros", optional = true }
```

```rust
// foo/src/lib.rs
pub trait Describe {
    fn describe(&self) -> String;
}

#[cfg(feature = "derive")]
pub use foo_macros::Describe;
```

Keep the macro crate and facade versions in step; users depend on `foo`, not `foo-macros`.

### Phase 3: Parse and validate input

```rust
// foo-macros/src/lib.rs
use proc_macro::TokenStream;
use quote::quote;
use syn::{parse_macro_input, Data, DeriveInput, Fields};

#[proc_macro_derive(Describe, attributes(describe))]
pub fn derive_describe(input: TokenStream) -> TokenStream {
    let input = parse_macro_input!(input as DeriveInput);
    expand_describe(&input)
        .unwrap_or_else(syn::Error::into_compile_error)
        .into()
}

fn expand_describe(input: &DeriveInput) -> syn::Result<proc_macro2::TokenStream> {
    let name = &input.ident;

    let fields = match &input.data {
        Data::Struct(data) => &data.fields,
        Data::Enum(data) => {
            return Err(syn::Error::new_spanned(
                data.enum_token,
                "Describe can only be derived for structs",
            ));
        }
        Data::Union(data) => {
            return Err(syn::Error::new_spanned(
                data.union_token,
                "Describe can only be derived for structs",
            ));
        }
    };

    if matches!(fields, Fields::Unit) {
        return Err(syn::Error::new_spanned(name, "Describe requires a struct with fields"));
    }

    let (impl_generics, ty_generics, where_clause) = input.generics.split_for_impl();
    let type_name = name.to_string();

    // Placeholder path: see Phase 4 for rename-safe resolution.
    Ok(quote! {
        #[automatically_derived]
        impl #impl_generics ::foo::Describe for #name #ty_generics #where_clause {
            fn describe(&self) -> ::std::string::String {
                ::std::format!("{} {{ ... }}", #type_name)
            }
        }
    })
}
```

`parse_macro_input!` turns parse errors into compile errors automatically; use it at the entry point.

Collecting several errors instead of stopping at the first:

```rust
fn validate_fields(fields: &syn::Fields) -> syn::Result<()> {
    let mut errors: Option<syn::Error> = None;
    for field in fields {
        for attr in &field.attrs {
            if attr.path().is_ident("describe") {
                let result = attr.parse_nested_meta(|meta| {
                    if meta.path.is_ident("skip") {
                        Ok(())
                    } else {
                        Err(meta.error("unknown describe option, expected skip"))
                    }
                });
                if let Err(e) = result {
                    match &mut errors {
                        Some(existing) => existing.combine(e),
                        None => errors = Some(e),
                    }
                }
            }
        }
    }
    match errors {
        Some(e) => Err(e),
        None => Ok(()),
    }
}
```

`meta.error(...)` attaches the message to the nested meta item; `attr.path()` is the `syn` v2 accessor.

### Phase 4: Resolve crate paths safely

Generated code that says `::foo::Describe` fails when the user writes `my_foo = { package = "foo", ... }`. Options:

1. **Facade-internal path:** generated code refers to items through the facade, and the facade is the crate users depend on. Still breaks on rename unless resolved.
2. **Helper attribute:** let users override the path:

```rust
// Usage: #[derive(Describe)] #[describe(crate = "my_foo")]
// The derive reads the literal and emits: ::my_foo::Describe
```

3. **Lookup at expansion time:** resolve the facade crate's name in the caller's dependency graph (helper crates exist for this), falling back to `::foo`.

Whichever you choose, document it. Inside the facade crate itself, generated code must use `crate::`, not `::foo::`, which is another reason to detect the defining crate.

Use `proc_macro2::Span::call_site()` or spans from parsed tokens for generated identifiers so errors and rust-analyzer point to sensible locations.

### Phase 5: Generate output

- Build output with `quote!` and interpolation (`#name`, `#(#items)*`).
- Use `quote::format_ident!` for generated names.
- Avoid generating large amounts of logic; call functions in the runtime crate.
- Use absolute paths for standard library items (`::std::`, `::core::`).
- For attribute macros, emit the original item plus additions unless replacement is intended.

### Phase 6: Test

```text
foo/tests/
├── ui.rs
└── ui/
    ├── derive_struct.rs          # pass
    ├── derive_enum.rs            # compile fail
    ├── derive_enum.stderr        # expected diagnostics
    └── unknown_option.rs
```

```rust
// foo/tests/ui.rs
#[test]
fn ui() {
    let t = trybuild::TestCases::new();
    t.pass("tests/ui/derive_struct.rs");
    t.compile_fail("tests/ui/derive_enum.rs");
}
```

```sh
cargo test --test ui
TRYBUILD=overwrite cargo test --test ui   # regenerate .stderr after reviewing the new output
```

Also add unit tests for pure parsing/validation helpers where they can be factored out of `proc_macro` types, and inspect expansions with `cargo expand`.

`.stderr` files can differ across compiler versions; pin the toolchain in CI or review diffs instead of blindly overwriting.

## Common Anti-patterns

| Anti-pattern | Why it hurts | Do instead |
|--------------|--------------|------------|
| `panic!("expected struct")` on user input | Ugly error pointing into the macro crate | `syn::Error::new_spanned(...).to_compile_error()` |
| `unwrap()` on attribute parsing | Same | Propagate `syn::Result` |
| Proc macros exported from a normal library crate | Not allowed by the compiler | Separate `proc-macro = true` crate |
| Users depending on `foo-macros` directly | Runtime traits unavailable; version skew | Re-export from facade |
| `syn` with `features = ["full", "extra-traits", "visit"]` by default | Slower builds | Enable only needed features |
| Helper attribute not listed in `attributes(...)` | Compiler rejects the attribute | Declare it |
| Ignoring generics | Derive fails on generic types | `split_for_impl()` |
| Hard-coded `::foo::` | Breaks renamed dependencies and use inside `foo` | Rename-safe path resolution |
| Only testing happy paths | Diagnostic regressions go unnoticed | `trybuild` compile-fail tests |
| Blindly running `TRYBUILD=overwrite` | Commits wrong diagnostics | Review `.stderr` diffs |

## Stop Rules

Stop and report (or ask) when:

- The macro's public syntax or helper attributes would change for existing users: flag as a potential breaking change.
- Path resolution strategy (rename support, facade layout) is undecided for a published crate.
- `trybuild` `.stderr` output differs and the cause (compiler version vs real regression) is unclear.
- Required tools or dependencies cannot be fetched (offline): report tests as `Not run`.
- The macro would need to run build-time code execution or access the network: reject that design.

## References

- [`references/crate-layout-and-syn-features.md`](references/crate-layout-and-syn-features.md) — crate split patterns, facade re-exports, `syn` v2 feature selection, generics handling, path resolution options.
- [`references/diagnostics-and-trybuild.md`](references/diagnostics-and-trybuild.md) — span-aware error patterns, helper attribute parsing, `trybuild` layout, `.stderr` maintenance, proc-macro review checklist.
