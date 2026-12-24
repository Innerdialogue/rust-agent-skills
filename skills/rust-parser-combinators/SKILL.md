---
name: rust-parser-combinators
description: Use this when writing or refactoring zero-copy Rust parsers with winnow or nom, producing clear contextual parse errors (cut_err, context), eliminating exponential backtracking bombs, or enforcing nesting and input size limits.
---

# Rust Parser Combinators

Build small, composable, zero-copy parsers over `&str` or `&[u8]` with `winnow` (or `nom`), commit with `cut_err` once a syntax branch is unambiguous so errors point to the exact fault, and enforce strict recursion and input limits against adversarial inputs.

## When to Use (and When Not To)

- **Use this skill** when parsing custom DSLs, wire protocols, log formats, config expressions, or binary headers with `winnow` or `nom`; improving cryptic parse errors; or hardening parsers against stack overflow and quadratic/exponential backtracking.
- **Do not use this skill** for:
  - Standard JSON/TOML/YAML config loading (use `serde` + `rust-config-and-env-loading`).
  - Simple CLI flag parsing (use `rust-clap-cli-design`).
  - Streaming raw byte framing off TCP sockets (use `rust-tcp-udp-and-tls-networking`).

## Core Rules

1. **Borrow slices (`&str` / `&[u8]`) for zero-copy parsing.** Return borrowed tokens or AST nodes referencing the input slice where practical; allocate `String`/`Vec` only when unescaping or decoupling lifetimes is genuinely required. See [references/winnow-and-nom-patterns.md](references/winnow-and-nom-patterns.md).
2. **Use `cut_err` + `context` to produce actionable errors.** Once a leading keyword, delimiter, or tag uniquely identifies a construct (e.g. `"let "` or `'{'`), wrap the remainder in `cut_err` so `alt` does not silently backtrack and report a vague top-level error.
3. **Eliminate backtracking bombs.** Never nest greedy/overlapping `alt` branches that re-parse the same prefix on failure. Left-factor common prefixes or dispatch on the next token/byte (e.g. `winnow::combinator::dispatch!`). See [references/backtracking-and-limits.md](references/backtracking-and-limits.md).
4. **Enforce explicit recursion depth and input-size limits.** Recursive grammars (nested JSON, expressions, S-expressions) can overflow the call stack on malicious input like `"((((...)))"`. Thread a remaining `depth: usize` counter through recursive parsers and cap total input length before parsing.
5. **Require full input consumption at the top-level entrypoint.** Use `Parser::parse` in `winnow` (or `nom::combinator::all_consuming`) so trailing garbage is rejected instead of silently ignored.

## Concrete Before / After Patterns

### Contextual Errors with `cut_err` and Bounded Nesting (`winnow`)

**Before (backtracks silently on syntax error, unbounded recursion overflows stack, ignores trailing garbage):**
```rust
use winnow::combinator::{alt, delimited, separated};
use winnow::prelude::*;
use winnow::token::take_while;

fn parse_expr<'i>(input: &mut &'i str) -> ModalResult<&'i str> {
    alt((
        delimited('(', parse_expr, ')'), // Unbounded recursion!
        take_while(1.., |c: char| c.is_ascii_alphanumeric()),
    ))
    .parse_next(input)
}
```

**After (depth-bounded recursion, `cut_err` + `context` after `'(`, full-input check):**
```rust
use winnow::combinator::{cut_err, preceded, terminated};
use winnow::error::{ContextError, StrContext, StrContextValue};
use winnow::prelude::*;
use winnow::token::take_while;

const MAX_DEPTH: usize = 64;

fn parse_ident<'i>(input: &mut &'i str) -> ModalResult<&'i str> {
    take_while(1.., |c: char| c.is_ascii_alphanumeric() || c == '_')
        .context(StrContext::Expected(StrContextValue::Description("identifier")))
        .parse_next(input)
}

fn parse_expr_depth<'i>(input: &mut &'i str, depth: usize) -> ModalResult<&'i str> {
    if depth == 0 {
        return Err(winnow::error::ErrMode::Cut(ContextError::new()));
    }
    if input.starts_with('(') {
        preceded(
            '(',
            cut_err(terminated(
                |i: &mut &'i str| parse_expr_depth(i, depth - 1),
                ')'.context(StrContext::Expected(StrContextValue::CharLiteral(')'))),
            )),
        )
        .context(StrContext::Label("parenthesized expression"))
        .parse_next(input)
    } else {
        parse_ident.parse_next(input)
    }
}

pub fn parse_root(input: &str) -> Result<&str, String> {
    (|i: &mut &str| parse_expr_depth(i, MAX_DEPTH))
        .parse(input) // Ensures entire input is consumed
        .map_err(|e| e.to_string())
}
```

## Anti-Patterns & Stop Rules

- **Leaving trailing unparsed bytes silently accepted**—always use `Parser::parse` (`winnow`) or `all_consuming` (`nom`) at the public entrypoint.
- **Putting `alt` over branches that share an expensive prefix**—causes O(2^n) backtracking on malformed input; left-factor or dispatch on the leading byte/token.
- **Using `unwrap()` / `expect()` or panicking slice indexing inside a parser**—parsers process untrusted input and must return `Err`, never panic.
- **Mixing semantic validation with low-level tokenization**—parse into a clean AST/tokens first, then validate semantics with clear domain errors.
- **Verification & Budget Mode:** Unit-test valid inputs, malformed inputs (checking error location/context), trailing garbage, empty input, and `depth == MAX_DEPTH + 1`. Report checks honestly as `Passed`, `Failed`, or `Not run`.

## References

- [references/winnow-and-nom-patterns.md](references/winnow-and-nom-patterns.md) — Idiomatic `winnow` vs `nom` combinators, zero-copy slicing, and `cut_err` / `context` diagnostics.
- [references/backtracking-and-limits.md](references/backtracking-and-limits.md) — Left-factoring, `dispatch!`, recursion depth caps, and parser fuzzing checklist.
