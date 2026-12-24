# Streams, TTY Detection, Color, and JSON Output

## Stream Separation Matrix

| Output Type | Stream | Notes |
| --- | --- | --- |
| Primary command output / `--json` | `stdout` | Must be parseable when piped |
| Errors, warnings, debug logs | `stderr` | Never mix into `stdout` |
| Progress bars / spinners | `stderr` | Only render when `io::stderr().is_terminal()` |
| Interactive prompts | `stderr` (prompt) / `stdin` (input) | Fail fast with actionable error if `!io::stdin().is_terminal()` and required input is missing |

## Color Precedence (`no-color.org` compliant)

1. `--color=always` -> color ON
2. `--color=never` -> color OFF
3. `NO_COLOR` env var present and non-empty -> color OFF
4. `TERM=dumb` -> color OFF
5. Otherwise -> color ON iff target stream `is_terminal()`

## Machine-Readable `--json` Rules

- Emit valid JSON (single object/array) or NDJSON (one JSON object per line for streaming commands).
- Keep field names `snake_case` and versioned or additive-only so downstream scripts do not break.
- Never emit ANSI color codes inside JSON output.
