# Preventing Backtracking Bombs and Stack Overflows

## Left-Factoring Expensive `alt` Branches

**Slow (re-parses `parse_ident` twice if `'('` is missing):**
```text
alt((
    (parse_ident, '(', parse_args, ')'),
    parse_ident,
))
```

**Fast (parses `parse_ident` once, then checks optional call suffix):**
```text
(parse_ident, opt(preceded('(', cut_err(terminated(parse_args, ')')))))
```

## Hardening Checklist for Untrusted Inputs

1. **Input length cap:** Reject inputs larger than your configured max (e.g. `1 MiB`) before invoking the parser.
2. **Recursion depth cap:** Pass `depth: usize` (e.g. `MAX_DEPTH = 64`) to every mutually recursive rule and return a cut error at `0`.
3. **Iteration cap:** Use bounded repetition (e.g. `repeat(0..=MAX_ITEMS, item)` in `winnow`) so an input of millions of tiny tokens cannot allocate unbounded `Vec`s.
4. **Zero-progress loop guard:** Ensure every parser inside `repeat` / `many0` consumes at least 1 byte on `Ok`; combinators that succeed on empty input inside a loop cause infinite loops.
5. **Fuzzing:** Pair untrusted-input parsers with `cargo-fuzz` / `proptest` to verify "never panics, never hangs, never OOMs" on arbitrary byte sequences.
