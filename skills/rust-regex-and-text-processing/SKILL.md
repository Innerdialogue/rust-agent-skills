---
name: rust-regex-and-text-processing
description: Process text and regular expressions safely and efficiently in Rust - compile regex::Regex once with LazyLock or OnceLock instead of inside loops, respect UTF-8 byte, char, and grapheme boundaries when slicing or truncating, avoid catastrophic backtracking when patterns or engines are untrusted, and build strings without quadratic reallocation. Use when code compiles a regex repeatedly, slices or truncates strings by index, parses text with hand-written scans, concatenates strings in loops, or accepts user-supplied patterns.
---

# Rust Regex and Text Processing

## Overview

Rust strings are UTF-8, so a "character" can be one byte, several bytes, or several `char` values combined into one user-perceived grapheme. Text bugs come from confusing these units, and text performance bugs come from repeating work: recompiling regexes, reallocating strings in loops, or scanning the same input many times. The `regex` crate guarantees linear-time matching, but compiling a pattern is far more expensive than running it.

**Core principle:** compile patterns once, operate on the right text unit (bytes for offsets, `char` for scalar values, graphemes for user-visible characters), and build output strings in linear time.

## When to Use

- `Regex::new` called inside a loop, request handler, or frequently called function.
- Panics like "byte index N is not a char boundary", or truncated text that splits characters or emoji.
- User-supplied patterns or search expressions.
- String building with `+`, `format!`, or repeated inserts inside loops.
- Choosing between `regex`, manual parsing, and `split`/`find`/`strip_prefix`.

**When NOT to use:** structured formats (JSON, CSV, TOML, URLs) should use a parser crate, not regexes. Simple prefix, suffix, or delimiter checks are clearer and faster with `str` methods.

## Rules

1. **Compile each static pattern once** in a `static` with `std::sync::LazyLock` (stable since Rust 1.80) or `OnceLock`. Never call `Regex::new` inside a loop or per request.
2. **Use `OnceLock` for patterns known only at runtime**, such as configuration; compile once and reuse.
3. **Treat regex match offsets as byte indices.** They are valid char boundaries, but they are not character counts.
4. **Never slice `str` at an arbitrary byte index.** Check `is_char_boundary`, or iterate with `char_indices`.
5. **Count what the user sees with grapheme clusters** (`unicode-segmentation`), not `len()` (bytes) or `chars().count()` (scalar values).
6. **Prefer `regex` over backtracking engines for untrusted input.** If you need backreferences or look-around (for example `fancy-regex` or `regress`), do not accept patterns from untrusted users without limits.
7. **Bound untrusted patterns and inputs.** Set `RegexBuilder::size_limit`, cap pattern length, and cap input size.
8. **Build strings with `push_str`/`write!` into a preallocated `String`**, or `collect` from an iterator. Avoid `s = s + part` and `s = format!("{s}{part}")` in loops.
9. **Use `str` methods for simple text checks** (`starts_with`, `split_once`, `strip_prefix`, `contains`, `trim`) instead of regexes.

## Compile once

Before (recompiles on every call):

```rust
pub fn is_slug(s: &str) -> bool {
    let re = regex::Regex::new(r"^[a-z0-9]+(?:-[a-z0-9]+)*$").unwrap();
    re.is_match(s)
}
```

After (compiled on first use, then reused):

```rust
use std::sync::LazyLock;
use regex::Regex;

static SLUG: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^[a-z0-9]+(?:-[a-z0-9]+)*$").expect("SLUG pattern is valid")
});

pub fn is_slug(s: &str) -> bool {
    SLUG.is_match(s)
}
```

`expect` is acceptable here because the pattern is a constant that either always compiles or never does; a failure shows up the first time the code runs, so cover it with a test.

Runtime-configured pattern:

```rust
use std::sync::OnceLock;
use regex::Regex;

static FILTER: OnceLock<Regex> = OnceLock::new();

pub fn init_filter(pattern: &str) -> Result<(), regex::Error> {
    let re = Regex::new(pattern)?;
    let _ = FILTER.set(re); // first initialization wins
    Ok(())
}

pub fn matches_filter(s: &str) -> bool {
    FILTER.get().is_some_and(|re| re.is_match(s))
}
```

If the project cannot use `LazyLock`, `once_cell::sync::Lazy` is the common alternative.

## UTF-8 boundaries

```rust
pub fn truncate_bytes(s: &str, max_bytes: usize) -> &str {
    if s.len() <= max_bytes {
        return s;
    }
    let mut end = max_bytes;
    while !s.is_char_boundary(end) {
        end -= 1;
    }
    &s[..end]
}

pub fn truncate_chars(s: &str, max_chars: usize) -> &str {
    match s.char_indices().nth(max_chars) {
        Some((byte_idx, _)) => &s[..byte_idx],
        None => s,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn never_splits_a_char() {
        let s = "héllo"; // 'é' is two bytes
        assert_eq!(truncate_bytes(s, 2), "h");
        assert_eq!(truncate_chars(s, 2), "hé");
        assert_eq!("héllo".len(), 6);
        assert_eq!("héllo".chars().count(), 5);
    }
}
```

Before: `&s[..max]` panics when `max` lands inside a multi-byte character.

Grapheme-aware truncation keeps emoji sequences and combining marks intact:

```rust
use unicode_segmentation::UnicodeSegmentation;

pub fn truncate_graphemes(s: &str, max: usize) -> &str {
    match s.grapheme_indices(true).nth(max) {
        Some((byte_idx, _)) => &s[..byte_idx],
        None => s,
    }
}
```

Details: [references/utf8-boundaries.md](references/utf8-boundaries.md).

## ReDoS and untrusted patterns

The `regex` crate uses finite automata and matches in time linear in the haystack for a fixed pattern, so classic catastrophic backtracking does not occur. Remaining risks:

- Very large compiled patterns slow searches; the worst case grows with pattern size.
- Backtracking engines that support backreferences or look-around can blow up on crafted input.
- Huge inputs cost linear time and memory for captures; cap sizes at the boundary.

```rust
use regex::RegexBuilder;

pub fn compile_user_pattern(pattern: &str) -> Result<regex::Regex, regex::Error> {
    RegexBuilder::new(pattern)
        .size_limit(1 << 20) // about 1 MiB of compiled program
        .build()
}
```

More: [references/regex-performance-and-redos.md](references/regex-performance-and-redos.md).

## Linear string building

Before (quadratic: each `+` allocates a new `String` and copies everything so far):

```rust
pub fn join_lines_slow(lines: &[String]) -> String {
    let mut out = String::new();
    for line in lines {
        out = out + line + "\n";
    }
    out
}
```

After (amortized linear):

```rust
pub fn join_lines(lines: &[String]) -> String {
    let total: usize = lines.iter().map(|l| l.len() + 1).sum();
    let mut out = String::with_capacity(total);
    for line in lines {
        out.push_str(line);
        out.push('\n');
    }
    out
}

pub fn join_with_commas(parts: &[&str]) -> String {
    parts.join(", ")
}
```

## Anti-patterns

- `Regex::new(...)` inside loops, handlers, or iterator closures.
- `unwrap()` on `Regex::new` with a pattern built from user input.
- Slicing or truncating `&str` by byte count without checking boundaries.
- Using `len()` as a character count for user-facing limits.
- Using `chars().count()` as a grapheme count for emoji or combining characters.
- Accepting untrusted patterns for a backtracking regex engine.
- `out = out + piece` or `out = format!("{out}{piece}")` in a loop.
- Parsing JSON, HTML, or CSV with regexes.

## Stop Rules

- Stop and ask before changing user-visible length limits from bytes to characters or graphemes; stored data and API contracts may depend on the old unit.
- If a pattern needs backreferences or look-around, confirm the engine choice and input trust level before switching crates.
- If text handling involves locale-sensitive collation or case mapping, confirm the required locale behaviour rather than assuming Unicode defaults.

## Verification Checklist

- [ ] Static regexes compiled once (`LazyLock`/`OnceLock`); no `Regex::new` in hot paths
- [ ] Patterns from configuration or users compiled with error handling and size limits
- [ ] All `str` slicing is on char boundaries; tests include multi-byte characters and emoji
- [ ] Length limits state their unit (bytes, chars, or graphemes)
- [ ] String building in loops is linear and preallocates when the size is known
- [ ] Untrusted input sizes are bounded
- [ ] `cargo test` passes, including non-ASCII cases

## References

- [references/regex-performance-and-redos.md](references/regex-performance-and-redos.md): compiling once, capture reuse, untrusted patterns, engine choice, and when not to use regex.
- [references/utf8-boundaries.md](references/utf8-boundaries.md): bytes vs chars vs graphemes, safe slicing, truncation, and case conversion pitfalls.
