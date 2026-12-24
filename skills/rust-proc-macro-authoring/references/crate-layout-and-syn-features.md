# Crate Layout and syn Features

Companion to [`../SKILL.md`](../SKILL.md).

## 1. Why proc macros need a separate crate

- A crate with `[lib] proc-macro = true` is compiled for the host and loaded by `rustc`.
- It may export only procedural macros; public functions, traits, and types cannot be exported from it.
- Therefore runtime traits and types used by generated code live in the facade or a shared runtime crate.

## 2. Layout options

| Layout | Crates | When |
|--------|--------|------|
| Two crates | `foo` (facade + runtime) + `foo-macros` | Default for derive macros |
| Three crates | `foo` + `foo-macros` + `foo-core` | Runtime types shared with other crates, or facade must stay light |
| Macro-only | `foo-macros` published directly | Function-like macros with no runtime support (rare for libraries) |

Facade re-export:

```rust
// foo/src/lib.rs
#[cfg(feature = "derive")]
#[doc(inline)]
pub use foo_macros::{Describe, route};
```

`#[doc(inline)]` shows the macro's docs on the facade's docs.rs page.

Feature flag notes:

- Making the macro optional keeps proc-macro compile cost away from users who only need runtime types.
- Features must stay additive; do not make `derive` disable other features.

## 3. syn v2 feature selection

```toml
[dependencies]
syn = { version = "2", default-features = false, features = ["derive", "parsing", "printing", "clone-impls", "proc-macro"] }
```

| Feature | Enables | Needed for |
|---------|---------|------------|
| `derive` | `DeriveInput`, `Data`, `Fields`, `Generics` data structures | Most macros (types exist, parsing needs `parsing`) |
| `parsing` | Parsing impls for the enabled syntax | Almost always |
| `printing` | `ToTokens` impls (needed by `quote!` interpolation of `syn` types) | Almost always when generating code |
| `clone-impls` | `Clone` for syntax types | When you clone parsed nodes |
| `full` | Full expressions, items, statements, patterns | Attribute/function-like macros parsing arbitrary Rust |
| `extra-traits` | `Debug`, `Eq`, `Hash` for syntax types | Debugging, tests |
| `visit` / `visit-mut` | AST visitors | Walking syntax trees |
| `proc-macro` | `syn::parse_macro_input!` and compiler `Span` interop | Required in proc-macro crates that use `parse_macro_input!`; part of `syn`'s default features, so lost with `default-features = false` |

Guidance: start minimal; add `full` only if you parse expressions or items beyond derive input. `syn` v2 renamed some APIs (`Attribute::path` is a method returning `&Path`; `Lit` parsing changed); check code written for `syn` v1 when migrating.

## 4. Generics with split_for_impl

```rust
fn impl_block(input: &syn::DeriveInput) -> proc_macro2::TokenStream {
    let name = &input.ident;
    let (impl_generics, ty_generics, where_clause) = input.generics.split_for_impl();
    quote::quote! {
        impl #impl_generics MyTrait for #name #ty_generics #where_clause {
            fn run(&self) {}
        }
    }
}
```

For `struct Wrapper<'a, T: Clone> where T: Send`:

| Piece | Expansion |
|-------|-----------|
| `#impl_generics` | `<'a, T: Clone>` |
| `#ty_generics` | `<'a, T>` |
| `#where_clause` | `where T: Send` |

Adding bounds required by generated code:

```rust
fn add_bounds(generics: &syn::Generics) -> syn::Generics {
    let mut g = generics.clone();
    for param in g.type_params_mut() {
        param.bounds.push(syn::parse_quote!(::core::fmt::Debug));
    }
    g
}
```

Consider whether the generated impl really needs the bound on the type parameter, or only on fields; unnecessary bounds restrict users.

## 5. Crate path resolution options

| Approach | Pros | Cons |
|----------|------|------|
| Hard-code `::foo::` | Simple | Breaks renames; fails inside `foo` itself |
| `#[foo(crate = "...")]` helper attribute | Explicit, no extra dependency | Users must add it when renaming |
| Expansion-time crate lookup | Works automatically, handles rename and self-use | Extra dependency; edge cases with multiple versions |
| Emit `$crate`-like paths | Not available: proc macros have no `$crate` | — |

Helper attribute skeleton:

```rust
fn crate_path(attrs: &[syn::Attribute]) -> syn::Result<syn::Path> {
    let mut found: Option<syn::Path> = None;
    for attr in attrs {
        if attr.path().is_ident("describe") {
            attr.parse_nested_meta(|meta| {
                if meta.path.is_ident("crate") {
                    let value: syn::LitStr = meta.value()?.parse()?;
                    found = Some(value.parse()?);
                    Ok(())
                } else if meta.path.is_ident("skip") {
                    Ok(())
                } else {
                    Err(meta.error("unknown describe option"))
                }
            })?;
        }
    }
    Ok(found.unwrap_or_else(|| syn::parse_quote!(::foo)))
}
```

Declare `crate` in `attributes(describe)` as part of the `describe` helper attribute.
