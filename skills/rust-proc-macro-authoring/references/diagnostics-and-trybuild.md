# Diagnostics and trybuild

Companion to [`../SKILL.md`](../SKILL.md).

## 1. Error construction

| API | Use |
|-----|-----|
| `syn::Error::new(span, msg)` | Error at a specific `Span` |
| `syn::Error::new_spanned(&node, msg)` | Error covering a parsed node (node must implement `ToTokens`) |
| `meta.error(msg)` | Error inside `parse_nested_meta` closures |
| `err.combine(other)` | Accumulate multiple errors |
| `err.to_compile_error()` | Token stream of `compile_error! { ... }` invocations |
| `err.into_compile_error()` | Same, consuming |

Entry-point pattern:

```rust
#[proc_macro_derive(Describe)]
pub fn derive_describe(input: proc_macro::TokenStream) -> proc_macro::TokenStream {
    let input = syn::parse_macro_input!(input as syn::DeriveInput);
    match expand(&input) {
        Ok(tokens) => tokens.into(),
        Err(err) => err.to_compile_error().into(),
    }
}

fn expand(_input: &syn::DeriveInput) -> syn::Result<proc_macro2::TokenStream> {
    Ok(proc_macro2::TokenStream::new())
}
```

Rules for good diagnostics:

- Point at the user's token, not at the whole item, when a specific field or attribute is wrong.
- Say what was expected: "expected `skip` or `rename = \"...\"`".
- Report all independent errors in one compilation when cheap to collect.
- Do not emit errors from generated code that the user cannot connect to their input; validate up front.

## 2. Helper attribute parsing (syn v2)

```rust
fn parse_rename(attr: &syn::Attribute) -> syn::Result<Option<String>> {
    let mut rename = None;
    attr.parse_nested_meta(|meta| {
        if meta.path.is_ident("rename") {
            let lit: syn::LitStr = meta.value()?.parse()?;
            rename = Some(lit.value());
            Ok(())
        } else if meta.path.is_ident("skip") {
            Ok(())
        } else {
            Err(meta.error("unsupported option"))
        }
    })?;
    Ok(rename)
}
```

Check for duplicated options and report the second occurrence with its span.

## 3. trybuild layout

```text
tests/
├── ui.rs
└── ui/
    ├── basic.rs
    ├── generic_struct.rs
    ├── renamed_dependency.rs
    ├── enum_rejected.rs
    └── enum_rejected.stderr
```

```toml
[dev-dependencies]
trybuild = "1"
```

- Each file in `tests/ui` is a separate crate compiled by `trybuild`.
- Pass tests fail if compilation fails.
- Compile-fail tests fail if compilation succeeds or if stderr differs from the `.stderr` file.
- On first run without a `.stderr`, `trybuild` writes a `wip` file; review it, then move it into place.

Environment:

```sh
TRYBUILD=overwrite cargo test --test ui   # write current stderr into .stderr files
```

## 4. stderr stability

| Cause of diff | Action |
|---------------|--------|
| Compiler version changed wording | Pin toolchain for UI tests or accept reviewed diff |
| Macro error message changed intentionally | Review and update `.stderr` |
| Macro error now points elsewhere | Check spans; may be a regression |
| Line numbers shifted | Update test file and `.stderr` together |

Normalise nothing by hand unless the project documents it; keep `.stderr` files committed.

## 5. Proc-macro review checklist

- [ ] Proc-macro crate has `proc-macro = true` and exports only macros.
- [ ] Facade re-exports macros; optional feature documented.
- [ ] `syn` features minimal; versions of `syn`, `quote`, `proc-macro2` current and compatible.
- [ ] No `panic!`/`unwrap`/`expect` reachable from user input.
- [ ] Errors use spans on the offending tokens.
- [ ] Helper attributes declared in `attributes(...)`.
- [ ] Generics, lifetimes, and where clauses handled.
- [ ] Crate path resolution works with renamed dependencies and inside the facade.
- [ ] Standard library paths are absolute.
- [ ] `trybuild` covers pass cases, generics, and each diagnostic.
- [ ] Expansion inspected with `cargo expand` for at least one representative input.
- [ ] Macro syntax changes assessed for SemVer impact.
