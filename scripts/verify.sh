#!/bin/sh
# verify.sh: validate the rust-agent-skills hub repository.
# POSIX sh / dash compatible. Run from anywhere: sh scripts/verify.sh

set -u

SKILLS="rust-systematic-debugging
rust-codebase-architecture
rust-code-simplification
rust-verification-before-completion
rust-safe-refactor
rust-constraint-gates
rust-receiving-code-review
rust-deprecation-migration
rust-finishing-a-branch
rust-dependency-upgrade
rust-test-driven-development
rust-performance-optimization"

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd -P)
cd "$REPO_ROOT" || exit 1

status=0
ok()   { printf 'OK      %s\n' "$1"; }
fail() { printf 'FAIL    %s\n' "$1"; status=1; }

TMP=$(mktemp -d) || { echo "FAIL    cannot create temporary directory"; exit 1; }
trap 'rm -rf -- "$TMP"' EXIT
trap 'exit 143' HUP INT TERM

echo "== Skill metadata =="
count=0
for s in $SKILLS; do
  count=$((count + 1))
  file="skills/$s/SKILL.md"
  if [ ! -f "$file" ]; then
    fail "MISSING $file"
    continue
  fi
  if [ "$(sed -n '1p' "$file" | tr -d '\r')" != "---" ]; then
    fail "BAD     $file does not start with YAML frontmatter"
    continue
  fi
  if ! awk 'NR > 1 && /^---[[:space:]]*\r?$/ { found = 1; exit } END { exit found ? 0 : 1 }' "$file"; then
    fail "BAD     $file frontmatter is not closed with ---"
    continue
  fi
  fm_value() {
    awk -v key="$1" '
      NR == 1 { next }
      /^---[[:space:]]*\r?$/ { exit }
      index($0, key ":") == 1 {
        value = substr($0, length(key) + 2)
        gsub(/\r/, "", value)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
        if (value ~ /^".*"$/ || value ~ /^'"'"'.*'"'"'$/) value = substr(value, 2, length(value) - 2)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
        print value
        exit
      }
    ' "$file"
  }
  name_value=$(fm_value name)
  desc_value=$(fm_value description)
  bad=0
  if [ -z "$name_value" ]; then
    fail "BAD     $file has no non-empty name: field"; bad=1
  elif [ "$name_value" != "$s" ]; then
    fail "BAD     $file name '$name_value' does not match folder '$s'"; bad=1
  fi
  if [ -z "$desc_value" ]; then
    fail "BAD     $file has no non-empty description: field"; bad=1
  fi
  if [ ! -d "skills/$s/references" ]; then
    fail "MISSING skills/$s/references/"; bad=1
  fi
  [ "$bad" -eq 0 ] && ok "$file (name=$name_value)"
done

# Exactly the 12 expected skill folders, nothing else.
extra=0
for d in skills/*/; do
  d=${d#skills/}; d=${d%/}
  found=0
  for s in $SKILLS; do [ "$d" = "$s" ] && found=1; done
  if [ "$found" -eq 0 ]; then fail "UNEXPECTED skills/$d/"; extra=1; fi
done
if [ "$count" -eq 12 ] && [ "$extra" -eq 0 ]; then
  ok "skills/ contains exactly the 12 expected skill folders"
fi

echo "== Apache-2.0 files for rust-safe-refactor =="
for f in skills/rust-safe-refactor/LICENSE skills/rust-safe-refactor/NOTICE; do
  if [ -s "$f" ]; then ok "$f"; else fail "MISSING or empty $f"; fi
done
if [ -f skills/rust-safe-refactor/LICENSE ] && ! grep -q 'Apache License' skills/rust-safe-refactor/LICENSE; then
  fail "skills/rust-safe-refactor/LICENSE is not the Apache License text"
fi

echo "== llms.txt links =="
if [ ! -f llms.txt ]; then
  fail "MISSING llms.txt"
else
  links=$(grep -o ']([^)]*)' llms.txt | sed 's/^](//; s/)$//' | sed 's/[[:space:]].*$//')
  n=0
  for l in $links; do
    case $l in
      http://*|https://*|mailto:*|\#*) continue ;;
    esac
    l=${l%%#*}
    n=$((n + 1))
    case $l in
      /*|*..*) fail "llms.txt link is not a safe relative path: $l"; continue ;;
    esac
    if [ ! -e "$l" ]; then fail "llms.txt link does not resolve: $l"; fi
  done
  for s in $SKILLS; do
    if ! printf '%s\n' $links | grep -qx "skills/$s/SKILL.md"; then
      fail "llms.txt does not list skills/$s/SKILL.md"
    fi
  done
  ok "checked $n relative llms.txt link(s)"
fi

echo "== Installer scripts =="
if [ -f scripts/install.sh ]; then
  if sh -n scripts/install.sh; then ok "sh -n scripts/install.sh"; else fail "sh -n scripts/install.sh"; fi
  if command -v dash >/dev/null 2>&1; then
    if dash -n scripts/install.sh; then ok "dash -n scripts/install.sh"; else fail "dash -n scripts/install.sh"; fi
  else
    echo "SKIP    dash not installed; dash -n scripts/install.sh not run"
  fi
else
  fail "MISSING scripts/install.sh"
fi
[ -f scripts/install.ps1 ] && ok "scripts/install.ps1 present" || fail "MISSING scripts/install.ps1"

if sh scripts/install.sh --list > "$TMP/list.txt" 2>&1; then
  listed=$(grep -c . "$TMP/list.txt")
  missing=0
  for s in $SKILLS; do grep -qx "$s" "$TMP/list.txt" || { fail "--list does not show $s"; missing=1; }; done
  if [ "$listed" -eq 12 ] && [ "$missing" -eq 0 ]; then
    ok "sh scripts/install.sh --list shows all 12 skills"
  else
    fail "sh scripts/install.sh --list listed $listed line(s), expected 12"
  fi
else
  fail "sh scripts/install.sh --list exited non-zero"
  cat "$TMP/list.txt"
fi

DEST="$TMP/install-target"
if sh scripts/install.sh --all --target "$DEST" > "$TMP/install.txt" 2>&1; then
  bad=0
  for s in $SKILLS; do
    if [ ! -f "$DEST/$s/SKILL.md" ]; then
      fail "not installed: $s/SKILL.md"; bad=1
    elif ! diff -r "skills/$s" "$DEST/$s" > /dev/null 2>&1; then
      fail "installed copy differs from skills/$s"; bad=1
    fi
  done
  installed=$(find "$DEST" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')
  [ "$installed" -eq 12 ] || { fail "installed $installed folder(s), expected 12"; bad=1; }
  [ "$bad" -eq 0 ] && ok "sh scripts/install.sh --all --target <tmp> installed all 12 skills identically"
else
  fail "sh scripts/install.sh --all --target <tmp> exited non-zero"
  cat "$TMP/install.txt"
fi

# The installer must refuse unknown names and path traversal.
for badname in ../escape 'a/b' rust-does-not-exist; do
  if sh scripts/install.sh --target "$TMP/reject" "$badname" > /dev/null 2>&1; then
    fail "installer accepted invalid skill name: $badname"
  fi
done
if [ -e "$TMP/reject" ] || [ -e "$TMP/escape" ]; then
  fail "installer wrote files for a rejected skill name"
else
  ok "installer rejects unknown skill names and path traversal"
fi

if sh scripts/install.sh --all --dry-run --target "$TMP/dry" > /dev/null 2>&1 && [ ! -e "$TMP/dry" ]; then
  ok "installer --dry-run writes nothing"
else
  fail "installer --dry-run failed or wrote files"
fi

echo
if [ "$status" -eq 0 ]; then
  echo "verify.sh: PASSED"
else
  echo "verify.sh: FAILED"
fi
exit "$status"
