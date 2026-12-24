# Red-Green Regression Verification Checklist

When claiming a bug fix is covered by a regression test, a test that merely passes *after* the fix does not prove it would have caught the bug.

## Standard Red-Green Sequence

1. **Write the regression test** targeting the exact reported symptom or edge case.
2. **Run it WITHOUT the fix (Red):**
   - Run the targeted test: `cargo test -p <crate> <test_name>`.
   - Confirm it **fails** for the expected reason (exact panic, wrong return value, or wrong error variant—not an unrelated compile error).
3. **Apply the minimal fix.**
4. **Run the same test WITH the fix (Green):**
   - Re-run `cargo test -p <crate> <test_name>` and confirm it passes (`>= 1 passed; 0 failed`).
5. **Run the full crate/workspace gates** (`cargo test`, `cargo doc --no-deps`, plus optional `clippy`/`fmt`) to verify zero regressions elsewhere.

## If You Already Wrote the Fix First

Verify the regression test retroactively before claiming coverage:
1. Temporarily revert only the fix (leaving the new test intact).
2. Run `cargo test -p <crate> <test_name>` and confirm it **fails** on the bug.
3. Restore the fix and re-run `cargo test -p <crate> <test_name>` + full `cargo test`.

## When Red-Green Cannot Be Run

If the environment prevents running Cargo (e.g. pasted snippet only, missing hardware/target, or read-only inspection):
- Do **not** claim red-green verification happened.
- Mark the regression test as **proposed** and `Not run`, provide the exact `cargo test -p <crate> <test_name>` command, and state what failure it should produce before the fix and what pass result it should produce after.
