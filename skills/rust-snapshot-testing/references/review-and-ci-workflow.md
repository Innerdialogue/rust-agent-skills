# Snapshot Review and CI Workflow

## Essential `cargo-insta` Commands

| Command | Purpose |
|---|---|
| `cargo install cargo-insta` | Install the interactive review CLI |
| `cargo insta test` | Run tests and record any changed snapshots as `.snap.new` |
| `cargo insta test --review` | Run tests and open interactive diff reviewer immediately |
| `cargo insta review` | Review pending `.snap.new` files one by one (accept/reject/skip) |
| `cargo insta test --unreferenced=warn` | Detect orphaned snapshot files whose tests were deleted or renamed |
| `INSTA_UPDATE=no cargo test` | Strict CI mode: fail on mismatch, never write `.snap.new` files |

## Inline vs File Snapshots

| Criterion | Inline (`@"..."`) | File (`snapshots/*.snap`) |
|---|---|---|
| Size | Small (1–15 lines) | Medium to large (15–150 lines) |
| Readability | High — expectation sits right in the test | Keeps test file concise |
| Best for | Error messages, short CLI lines, compact JSON | Rendered HTML/Markdown, AST dumps, multi-section reports |
| Updating | `cargo insta review` rewrites the literal in-place | Updates `.snap` file under `snapshots/` |

## CI Checklist

1. Set `INSTA_UPDATE=no` in CI so tests never create `.snap.new` files or silently pass.
2. Add `*.snap.new` to `.gitignore` so unreviewed drafts are never committed by accident.
3. Periodically run `cargo insta test --unreferenced=reject` to prune dead snapshots after test renames or removals.
4. Keep snapshot files in the same crate/module directory (`snapshots/` default) so PR diffs clearly connect code changes to snapshot changes.
