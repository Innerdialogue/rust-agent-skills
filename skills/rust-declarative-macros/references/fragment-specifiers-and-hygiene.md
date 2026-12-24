# Fragment Specifiers and Hygiene

Companion to [`../SKILL.md`](../SKILL.md).

## 1. Fragment specifier reference

| Specifier | Matches | Notes |
|-----------|---------|-------|
| `item` | An item (fn, struct, impl, use, ...) | Item generation macros |
| `block` | `{ ... }` | Only braced blocks |
| `stmt` | A statement without trailing semicolon requirements varying by context | Statement lists |
| `pat` | A full pattern, including or-patterns (`A \| B`) | Match arms |
| `pat_param` | A pattern without top-level `\|` | Function-parameter-like positions; looser follow set |
| `expr` | An expression | Grammar depends on the defining crate's edition |
| `expr_2021` | An edition 2021 expression | Stable since Rust 1.65 |
| `ty` | A type | Includes `impl Trait`, references, paths |
| `path` | A path | No generic arguments in angle brackets unless qualified |
| `ident` | Identifier or keyword | Can be pasted into names only via proc macros; `macro_rules!` cannot concatenate identifiers |
| `lifetime` | `'a` | Lifetime parameters |
| `literal` | Literal, optionally negated | Numbers, strings, chars, bools |
| `meta` | Attribute meta item | Forwarding `#[...]` contents |
| `vis` | Visibility, possibly empty | Must be followed by specific tokens |
| `tt` | One token tree | A single token or a delimited group |

`macro_rules!` cannot create new identifiers by concatenation. If you need generated names, either take the names as `ident` inputs from the caller or use a proc macro.

## 2. Follow-set rules (summary)

| Fragment | Tokens allowed immediately after it in a matcher |
|----------|--------------------------------------------------|
| `expr`, `stmt` | `=>`, `,`, `;` |
| `ty`, `path` | `=>`, `,`, `=`, `\|`, `;`, `:`, `>`, `>>`, `[`, `{`, `as`, `where` |
| `pat` | `=>`, `,`, `=`, `\|`, `if`, `in` |
| `pat_param` | Same as `ty`/`path` |
| `vis` | `,`, an `ident`, or one of several keywords that can start an item |
| `tt`, `ident`, `literal`, `block`, `item`, `meta`, `lifetime` | Anything |

If a matcher needs a token not in the follow set, capture with `tt` and re-parse in an internal rule, or restructure the syntax.

## 3. Edition 2024 `expr` change

- Edition 2024 `expr` matches expressions in the 2024 grammar: it includes `const { ... }` block expressions and excludes `_`.
- `expr_2021` keeps matching edition 2021 expressions.
- The edition that matters is the edition of the crate **defining** the macro.
- Symptom after migrating a macro crate to edition 2024: a downstream macro that forwards captured `expr` fragments reports a mismatch. Fix by choosing `expr_2021` where 2021 grammar is required, or by updating the forwarding macro.

## 4. Hygiene boundaries

| Construct introduced in macro | Hygienic? | Consequence |
|-------------------------------|-----------|-------------|
| Local variable (`let x`) | Yes | Does not clash with caller `x` |
| Loop / block labels | Yes | Separate from caller labels |
| Item names (fn, struct, const) | No | Visible to caller; collisions possible |
| Paths (`Vec`, `std::...`, trait names) | No | Resolved in the caller's context unless absolute or `$crate` |
| Lifetimes | Mostly treated like identifiers from context | Prefer caller-provided lifetime names |

Checklist for exported macros:

- [ ] Every reference to the defining crate uses `$crate::`.
- [ ] Every standard library reference uses `::core::`, `::std::`, or `::alloc::`.
- [ ] Helper macros called from the expansion are exported and invoked via `$crate::`.
- [ ] Generated items are hidden or named by caller-supplied identifiers.
- [ ] Trait methods used in expansions are fully qualified (`<T as ::core::convert::Into<_>>::into`) when ambiguity is possible.

## 5. Repetition syntax

```text
$( ... ) SEP *      zero or more, separated by SEP (optional)
$( ... ) SEP +      one or more
$( ... )?           zero or one (no separator)
$(,)?               optional trailing comma
```

All metavariables inside one repetition must be repeated together with the same operator and depth.
