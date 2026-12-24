# Regex Performance and ReDoS

## Compilation cost

Compiling a regex parses the pattern, builds an intermediate representation, and prepares matching engines. That work is typically much more expensive than a single match, so compiling per call dominates short matches.

```rust
use std::sync::LazyLock;
use regex::Regex;

static KV: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$").expect("KV pattern is valid")
});

pub fn parse_kv(line: &str) -> Option<(&str, &str)> {
    let caps = KV.captures(line)?;
    Some((caps.get(1)?.as_str(), caps.get(2)?.as_str()))
}
```

The returned slices borrow `line`, not the regex, so no allocation is needed.

## Reuse capture allocations

`captures` allocates a capture storage. When scanning many inputs in a tight loop, reuse it:

```rust
use regex::{CaptureLocations, Regex};

pub fn count_matches_with_group(re: &Regex, lines: &[&str]) -> usize {
    let mut locs: CaptureLocations = re.capture_locations();
    lines
        .iter()
        .filter(|line| re.captures_read(&mut locs, line).is_some())
        .count()
}
```

Only do this when profiling shows capture allocation matters.

## Sets of patterns

For many literal or regex patterns matched against the same text, use `RegexSet` (regex crate) or `AhoCorasick` (aho-corasick crate) instead of looping over patterns.

```rust
use regex::RegexSet;

pub fn matched_rules(text: &str) -> Vec<usize> {
    let set = RegexSet::new([r"error", r"warn(ing)?", r"fatal"]).expect("valid patterns");
    set.matches(text).into_iter().collect()
}
```

Hoist the `RegexSet` into a `LazyLock` if it is reused.

## ReDoS

Regular expression denial of service happens when matching takes super-linear time on crafted input.

| Engine type | Examples | Risk with crafted input |
|---|---|---|
| Finite automata | `regex` | Linear in haystack length for a fixed pattern; large patterns increase the constant and worst case |
| Backtracking | `fancy-regex`, `regress`, PCRE-style engines | Can be exponential on patterns with nested repetition and ambiguous alternatives |

Guidelines:

- Default to `regex` for untrusted haystacks.
- If backreferences or look-around force a backtracking engine, keep patterns developer-controlled, cap input length, and test with adversarial inputs.
- Never compile user-provided patterns without limits on pattern length and compiled size.

```rust
use regex::RegexBuilder;

pub fn compile_limited(pattern: &str) -> Result<regex::Regex, String> {
    if pattern.len() > 1_000 {
        return Err("pattern too long".to_string());
    }
    RegexBuilder::new(pattern)
        .size_limit(1 << 20)
        .build()
        .map_err(|e| e.to_string())
}
```

Also bound the haystack size before matching when input comes from the network.

## When not to use regex

| Task | Prefer |
|---|---|
| Prefix or suffix test | `starts_with`, `ends_with`, `strip_prefix`, `strip_suffix` |
| Split on a delimiter | `split`, `split_once`, `rsplit_once` |
| Trim whitespace | `trim`, `trim_start`, `trim_end` |
| Check membership of a character | `contains`, `chars().all(...)` |
| Structured formats | A dedicated parser crate |
| Nested grammars | A parser (combinators or generated) |

## Testing

- Include empty input, non-ASCII input, and very long input.
- Test that invalid user patterns return an error rather than panicking.
- For performance-sensitive matching, benchmark with realistic inputs rather than asserting wall-clock time in unit tests.
