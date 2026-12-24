# UTF-8 Boundaries: Bytes, Chars, and Graphemes

## Three units

| Unit | Rust API | Counts |
|---|---|---|
| Byte | `s.len()`, byte indices | UTF-8 code units |
| `char` (Unicode scalar value) | `s.chars()` | Code points, excluding surrogates |
| Grapheme cluster | `unicode_segmentation` | User-perceived characters |

```rust
use unicode_segmentation::UnicodeSegmentation;

pub fn units(s: &str) -> (usize, usize, usize) {
    (s.len(), s.chars().count(), s.graphemes(true).count())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn units_differ() {
        assert_eq!(units("e\u{301}"), (3, 2, 1)); // e + combining acute
        assert_eq!(units("abc"), (3, 3, 3));
    }
}
```

State which unit a limit uses, for example "display name: at most 32 graphemes" or "payload: at most 1024 bytes".

## Safe slicing

`&s[a..b]` panics if `a` or `b` is out of bounds or not on a char boundary.

```rust
pub fn safe_slice(s: &str, start: usize, end: usize) -> Option<&str> {
    if start <= end && s.is_char_boundary(start) && s.is_char_boundary(end) {
        Some(&s[start..end])
    } else {
        None
    }
}

pub fn floor_boundary(s: &str, mut i: usize) -> usize {
    i = i.min(s.len());
    while !s.is_char_boundary(i) {
        i -= 1;
    }
    i
}
```

`floor_boundary` relies on index 0 always being a char boundary.

Regex match positions are byte offsets on char boundaries, so slicing with `m.start()..m.end()` is safe:

```rust
use regex::Regex;

pub fn first_word(re: &Regex, s: &str) -> Option<String> {
    re.find(s).map(|m| s[m.start()..m.end()].to_string())
}
```

Do not, however, use those offsets as character positions in user-facing messages without converting them.

## Converting between byte and char positions

```rust
pub fn byte_to_char_index(s: &str, byte_idx: usize) -> Option<usize> {
    if !s.is_char_boundary(byte_idx) {
        return None;
    }
    Some(s[..byte_idx].chars().count())
}
```

## Truncation with an ellipsis

```rust
pub fn shorten_chars(s: &str, max_chars: usize) -> String {
    if s.chars().count() <= max_chars {
        return s.to_string();
    }
    if max_chars == 0 {
        return String::new();
    }
    let keep = max_chars - 1;
    let end = s.char_indices().nth(keep).map_or(s.len(), |(i, _)| i);
    let mut out = String::with_capacity(end + 3);
    out.push_str(&s[..end]);
    out.push('…');
    out
}
```

## Case conversion

`to_lowercase` and `to_uppercase` can change the number of `char`s and bytes (for example German `ß` uppercases to `SS`). Do not assume case conversion preserves length or indices. For ASCII-only protocols use `eq_ignore_ascii_case` and `make_ascii_lowercase`.

```rust
pub fn same_ascii_keyword(a: &str, b: &str) -> bool {
    a.eq_ignore_ascii_case(b)
}
```

## Iterating by grapheme

```rust
use unicode_segmentation::UnicodeSegmentation;

pub fn reverse_graphemes(s: &str) -> String {
    s.graphemes(true).rev().collect()
}
```

Reversing by `chars()` can separate combining marks or emoji components from their base.
