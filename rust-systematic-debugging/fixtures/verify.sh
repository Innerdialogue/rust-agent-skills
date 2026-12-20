#!/bin/sh
# Verifies the rust-systematic-debugging fixtures. POSIX sh + cargo only.
# Exit 0 if every fixture behaves as expected, 1 otherwise.
# Build output goes to a private temporary directory, so an inherited
# CARGO_TARGET_DIR (e.g. a shared CI target folder) is never used or cleaned.
# The temporary directory is removed on exit; no target/ is left in the fixtures.
set -u
cd "$(dirname "$0")" || exit 1
fails=0

tmp_root=$(mktemp -d "${TMPDIR:-/tmp}/rsd-verify.XXXXXX") || exit 1
trap 'rm -rf "$tmp_root"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

check() { # dir expected_exit expected_text label
  crate_target="$tmp_root/$(printf '%s' "$1" | tr '/' '_')"
  out=$(cd "$1" && CARGO_TARGET_DIR="$crate_target" cargo test 2>&1)
  code=$?
  if [ "$code" -eq "$2" ] && printf '%s' "$out" | grep -qF "$3"; then
    echo "OK    $4 (exit $code)"
  else
    echo "BAD   $4 (exit $code, expected $2)"
    fails=$((fails + 1))
  fi
  if printf '%s' "$out" | grep -q '^warning'; then
    echo "WARN  $4 produced compiler warnings"
    fails=$((fails + 1))
  fi
}

check a-panic-overflow/failing 101 "attempt to subtract with overflow" "A failing repro (expected failure)"
check a-panic-overflow/fixed 0 "3 passed" "A fixed"
check b-logic-regression/failing 101 "assertion failed: in_inclusive_range(20, 10, 20)" "B failing repro (expected failure)"
check b-logic-regression/fixed 0 "4 passed" "B fixed"

if [ "$fails" -eq 0 ]; then echo "All fixture checks matched expectations."; exit 0; fi
echo "$fails fixture check(s) did not match expectations."
exit 1
