#!/bin/sh
# verify.sh: validate the rust-agent-skills hub repository.
# POSIX sh / dash compatible. Run from anywhere: sh scripts/verify.sh
#
# Discovers every skill folder under skills/ (skills/<name>/SKILL.md), so it
# keeps working as skills are added. Expects at least MIN_SKILLS skills.

set -u

MIN_SKILLS=105

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd -P)
cd "$REPO_ROOT" || exit 1

status=0
ok()   { printf 'OK      %s\n' "$1"; }
fail() { printf 'FAIL    %s\n' "$1"; status=1; }

TMP=$(mktemp -d) || { echo "FAIL    cannot create temporary directory"; exit 1; }
trap 'rm -rf -- "$TMP"' EXIT
trap 'exit 143' HUP INT TERM

# Discover skill folders: directories skills/<name>/ that contain SKILL.md.
: > "$TMP/skills.txt"
for d in skills/*/; do
  [ -d "$d" ] || continue
  n=${d%/}
  n=${n##*/}
  if [ -f "$d/SKILL.md" ]; then
    printf '%s\n' "$n" >> "$TMP/skills.txt"
  else
    fail "MISSING ${d%/}/SKILL.md"
  fi
done
LC_ALL=C sort "$TMP/skills.txt" -o "$TMP/skills.txt"
SKILL_COUNT=$(grep -c . "$TMP/skills.txt")

echo "== Skill metadata =="
bad_meta=0
while IFS= read -r s; do
  file="skills/$s/SKILL.md"
  case $s in
    *[!a-z0-9-]*|-*|*-) fail "BAD     skill folder name is not a plain lowercase slug: $s"; bad_meta=1 ;;
  esac
  if [ "$(sed -n '1p' "$file" | tr -d '\r')" != "---" ]; then
    fail "BAD     $file does not start with YAML frontmatter"; bad_meta=1
    continue
  fi
  if ! awk 'NR > 1 && /^---[[:space:]]*\r?$/ { found = 1; exit } END { exit found ? 0 : 1 }' "$file"; then
    fail "BAD     $file frontmatter is not closed with ---"; bad_meta=1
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
  if [ -z "$name_value" ]; then
    fail "BAD     $file has no non-empty name: field"; bad_meta=1
  elif [ "$name_value" != "$s" ]; then
    fail "BAD     $file name '$name_value' does not match folder '$s'"; bad_meta=1
  fi
  if [ -z "$desc_value" ]; then
    fail "BAD     $file has no non-empty description: field"; bad_meta=1
  fi
  case $desc_value in
    '>'|'|'|'>-'|'|-'|'>+'|'|+') fail "BAD     $file description: must be a single-line value"; bad_meta=1 ;;
  esac
  if [ ! -d "skills/$s/references" ]; then
    fail "MISSING skills/$s/references/"; bad_meta=1
  fi
done < "$TMP/skills.txt"

if [ "$SKILL_COUNT" -lt "$MIN_SKILLS" ]; then
  fail "skills/ contains $SKILL_COUNT skill folder(s), expected at least $MIN_SKILLS"
elif [ "$bad_meta" -eq 0 ]; then
  ok "skills/ contains $SKILL_COUNT skill folders, each with valid frontmatter (name matches folder, non-empty description) and references/"
fi

echo "== Skill references links =="
# Every Markdown link in skills/**/*.md whose target is inside a references/
# folder must resolve. Links to fixtures/ in the 12 flagship skills point at
# their standalone repositories and are intentionally not checked here.
find skills -type f -name '*.md' | LC_ALL=C sort > "$TMP/md.txt"
: > "$TMP/links.txt"
while IFS= read -r f; do
  grep -o ']([^)]*)' "$f" 2>/dev/null | sed 's/^](//; s/)$//; s/^<//; s/>$//; s/[[:space:]].*$//' |
    while IFS= read -r l; do printf '%s\t%s\n' "$f" "$l"; done >> "$TMP/links.txt"
done < "$TMP/md.txt"
ref_total=0
ref_bad=0
TAB=$(printf '\t')
while IFS="$TAB" read -r f l; do
  case $l in
    http://*|https://*|mailto:*|\#*|"") continue ;;
  esac
  l=${l%%#*}
  [ -n "$l" ] || continue
  case "/$l" in
    */references/*) ;;
    *) continue ;;
  esac
  ref_total=$((ref_total + 1))
  case $l in
    /*) fail "references link is not relative: $f -> $l"; ref_bad=1; continue ;;
  esac
  dir=${f%/*}
  if [ ! -e "$dir/$l" ]; then
    fail "references link does not resolve: $f -> $l"; ref_bad=1
  fi
done < "$TMP/links.txt"
[ "$ref_bad" -eq 0 ] && ok "checked $ref_total references link(s) in skill files; all resolve"

echo "== Apache-2.0 files for rust-safe-refactor =="
for f in skills/rust-safe-refactor/LICENSE skills/rust-safe-refactor/NOTICE; do
  if [ -s "$f" ]; then ok "$f"; else fail "MISSING or empty $f"; fi
done
if [ -f skills/rust-safe-refactor/LICENSE ] && ! grep -q 'Apache License' skills/rust-safe-refactor/LICENSE; then
  fail "skills/rust-safe-refactor/LICENSE is not the Apache License text"
fi

echo "== Documentation links =="
for doc in README.md AGENTS.md llms.txt; do
  if [ ! -f "$doc" ]; then
    fail "MISSING $doc"
    continue
  fi
  n=0
  bad=0
  for l in $(grep -o ']([^)]*)' "$doc" | sed 's/^](//; s/)$//' | sed 's/[[:space:]].*$//'); do
    case $l in
      http://*|https://*|mailto:*|\#*) continue ;;
    esac
    l=${l%%#*}
    [ -n "$l" ] || continue
    n=$((n + 1))
    case $l in
      /*|*..*) fail "$doc link is not a safe relative path: $l"; bad=1; continue ;;
    esac
    if [ ! -e "$l" ]; then fail "$doc link does not resolve: $l"; bad=1; fi
  done
  if [ "$doc" != "AGENTS.md" ]; then
    links=$(grep -o ']([^)]*)' "$doc" | sed 's/^](//; s/)$//; s/[[:space:]].*$//; s/#.*$//')
    while IFS= read -r s; do
      if ! printf '%s\n' $links | grep -qx "skills/$s/SKILL.md"; then
        fail "$doc does not link skills/$s/SKILL.md"; bad=1
      fi
    done < "$TMP/skills.txt"
  fi
  if [ "$bad" -eq 0 ]; then
    if [ "$doc" = "AGENTS.md" ]; then ok "$doc: $n relative link(s) resolve"; else ok "$doc: $n relative link(s) resolve and all $SKILL_COUNT skills are linked"; fi
  fi
done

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
  if cmp -s "$TMP/list.txt" "$TMP/skills.txt"; then
    ok "sh scripts/install.sh --list shows all $SKILL_COUNT skills"
  else
    fail "sh scripts/install.sh --list does not match the skill folders under skills/"
    diff "$TMP/skills.txt" "$TMP/list.txt" | head -20
  fi
else
  fail "sh scripts/install.sh --list exited non-zero"
  cat "$TMP/list.txt"
fi

DEST="$TMP/install-target"
if sh scripts/install.sh --all --target "$DEST" > "$TMP/install.txt" 2>&1; then
  bad=0
  while IFS= read -r s; do
    if [ ! -f "$DEST/$s/SKILL.md" ]; then
      fail "not installed: $s/SKILL.md"; bad=1
    elif ! diff -r "skills/$s" "$DEST/$s" > /dev/null 2>&1; then
      fail "installed copy differs from skills/$s"; bad=1
    fi
  done < "$TMP/skills.txt"
  installed=$(find "$DEST" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')
  [ "$installed" -eq "$SKILL_COUNT" ] || { fail "installed $installed folder(s), expected $SKILL_COUNT"; bad=1; }
  [ "$bad" -eq 0 ] && ok "sh scripts/install.sh --all --target <tmp> installed all $SKILL_COUNT skills identically"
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

# The installer must refuse to install into the repository's own skills/ directory.
if sh scripts/install.sh --all --dry-run --target "$REPO_ROOT/skills" > /dev/null 2>&1; then
  fail "installer accepted the repository's own skills/ directory as --target"
else
  ok "installer refuses to install into the repository's own skills/ directory"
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
