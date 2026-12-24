# `winnow` and `nom` Patterns

## Core Combinator Mapping

| Concept | `winnow` (0.6+/0.7+) | `nom` (7/8) |
| --- | --- | --- |
| Input signature | `fn p<'i>(i: &mut &'i str) -> ModalResult<T>` | `fn p(i: &str) -> IResult<&str, T>` |
| Commit (no backtrack) | `cut_err(parser)` | `cut(parser)` |
| Error label | `.context(StrContext::Label("..."))` | `context("...", parser)` |
| Full input required | `parser.parse(input)` | `all_consuming(parser)(input)` |
| Fast prefix dispatch | `dispatch! { any; ... }` | `match` on first byte / peek |
| Zero-copy slice | `.take()` (captures matched `&str`/`&[u8]`) | `recognize(parser)` |

## Zero-Copy Tips

- Prefer `&'i str` / `&'i [u8]` in AST nodes when the AST does not outlive the input buffer.
- Use `Cow<'i, str>` for strings that *usually* contain no escape sequences: borrow directly when clean, allocate `Cow::Owned` only when an escape (`\n`, `\"`) is actually encountered.
- Avoid converting `&[u8]` to `String` just to match ASCII tokens—use byte literals (`b"GET "`) and `std::str::from_utf8` only on validated slices.
