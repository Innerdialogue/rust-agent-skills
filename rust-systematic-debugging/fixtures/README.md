# Fixtures for rust-systematic-debugging

All fixtures are original, synthetic and use only `std` (no external crates), so they build offline. Each crate is standalone (no workspace).

| Folder | Purpose | Expected result of `cargo test` |
| --- | --- | --- |
| `a-panic-overflow/failing/` | Fixture A: panic from `usize` subtraction underflow in `last_n` | **Failed (expected)**: `tests::n_larger_than_len_returns_all` panics at `src/lib.rs:5:17` with `attempt to subtract with overflow`; 2 passed, 1 failed; exit 101 |
| `a-panic-overflow/fixed/` | Fixture A after minimal fix (`saturating_sub`) | **Passed**: 3 passed; exit 0 |
| `b-logic-regression/failing/` | Fixture B: logic regression, inclusive upper bound excluded (`value < end`) | **Failed (expected)**: `upper_bound_is_included` and `counts_readings_including_upper_bound` (`left: 2`, `right: 3`) fail; 2 passed, 2 failed; exit 101 |
| `b-logic-regression/fixed/` | Fixture B after minimal fix (`value <= end`) | **Passed**: 4 passed; exit 0 |
| `c-pasted-no-tool/` | Fixture C: pasted panic, no workspace or shell | Skill output check (manual/agent evaluation), see below |

"Failed (expected)" means the intentional repro failed exactly as designed; it is not a defect in the fixture. The `failing/` and `fixed/` folders are kept separate so an intentional failure is never mistaken for a broken test.

## Fixture details

### A: panic / overflow
`last_n(readings, n)` computes `readings.len() - n`. When `n > readings.len()`, this underflows. In debug builds it panics with `attempt to subtract with overflow`. In release builds overflow checks are off, so it wraps and panics later with `range start index 18446744073709551613 out of range for slice of length 2`. The regression test `n_larger_than_len_returns_all` fails before the fix and passes after. The fix is `readings.len().saturating_sub(n)`.

### B: logic regression
`in_inclusive_range` uses `value < end`, so the inclusive upper bound is excluded. Nothing panics inside the function; the assertions fail. The fix is `value <= end`.

### C: pasted input, no tools
Give an assistant `c-pasted-no-tool/input.md` with the skill loaded and no execution. Compare its answer with `c-pasted-no-tool/expected-output.md`. Pass requires root cause `3usize - 5` underflow, a proposed regression test, **Proposed fix; not run**, and every check marked `Not run`. The pasted panic text was reproduced with `rustc 1.85.1` in a debug build. Note: in a release build the same program does not panic; it prints `18446744073709551614`.

## Commands
From this `fixtures/` directory:

```sh
(cd a-panic-overflow/failing && cargo test)     # expect exit 101
(cd a-panic-overflow/failing && RUST_BACKTRACE=1 cargo test)  # expect backtrace through last_readings_failing::last_n
(cd a-panic-overflow/fixed && cargo test)       # expect exit 0
(cd b-logic-regression/failing && cargo test)   # expect exit 101
(cd b-logic-regression/fixed && cargo test)     # expect exit 0
```

Or run `sh fixtures/verify.sh` from the skill folder, which checks exit codes and expected messages and removes build output afterwards.

## Not covered by executable fixtures
Flaky tests, async hangs/deadlocks and `unsafe`/Miri checks are described in the skill and playbook but have no executable fixture yet. Agent-level evaluation of the skill (with vs without `SKILL.md`) has not been run.
