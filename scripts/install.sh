#!/bin/sh
# install.sh: install rust-agent-skills skill folders into an agent's skills directory.
# POSIX sh / dash compatible. Run from anywhere: sh scripts/install.sh [options] [skill ...]

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd -P)
SRC_ROOT="$REPO_ROOT/skills"

usage() {
  cat <<'EOF'
Usage: sh scripts/install.sh [options] [skill ...]

Install Rust agent skills from this repository into a coding agent's skills directory.

Options:
  --list                 List the available skills and exit.
  --all                  Install all available skills.
  --target TARGET        cursor, claude, codex, or a directory path (default: cursor).
                           cursor -> ${HOME}/.cursor/skills
                           claude -> ${HOME}/.claude/skills
                           codex  -> ${HOME}/.codex/skills
  --dry-run              Show what would be installed without writing anything.
  -h, --help             Show this help and exit.

Skills can be given by name (rust-systematic-debugging) or by short alias
(systematic-debugging). The alias rust-tdd (or tdd) means rust-test-driven-development.

Examples:
  sh scripts/install.sh --list
  sh scripts/install.sh --all --target claude
  sh scripts/install.sh --target cursor rust-systematic-debugging rust-tdd
  sh scripts/install.sh --all --target ./my-skills --dry-run

If a skill folder already exists in the target, it is replaced with the version
from this repository.
EOF
}

die() {
  printf 'install.sh: error: %s\n' "$1" >&2
  exit 1
}

# Discover every skill folder (skills/<name>/SKILL.md) so the installer scales
# with the repository. Only plain lowercase names are accepted.
discover_skills() {
  for d in "$SRC_ROOT"/*/; do
    [ -f "${d}SKILL.md" ] || continue
    n=${d%/}
    n=${n##*/}
    case $n in
      *[!a-z0-9-]*|-*|*-|*--*|"") continue ;;
    esac
    printf '%s\n' "$n"
  done | LC_ALL=C sort
}

SKILLS=$(discover_skills)
[ -n "$SKILLS" ] || die "no skills found under $SRC_ROOT"

list_skills() {
  for s in $SKILLS; do
    printf '%s\n' "$s"
  done
}

# Print the canonical skill name for a given name or alias; fail if unknown.
resolve_skill() {
  req=$1
  case $req in
    rust-tdd|tdd) req=rust-test-driven-development ;;
  esac
  for s in $SKILLS; do
    if [ "$req" = "$s" ] || [ "rust-$req" = "$s" ]; then
      printf '%s\n' "$s"
      return 0
    fi
  done
  return 1
}

is_selected() {
  for s in $SELECTED; do
    [ "$s" = "$1" ] && return 0
  done
  return 1
}

TARGET_SPEC=cursor
DO_LIST=0
DO_ALL=0
DRY_RUN=0
SELECTED=""

while [ $# -gt 0 ]; do
  case $1 in
    --list) DO_LIST=1 ;;
    --all) DO_ALL=1 ;;
    --dry-run) DRY_RUN=1 ;;
    -h|--help) usage; exit 0 ;;
    --target)
      [ $# -ge 2 ] || die "--target requires a value (cursor, claude, codex, or a directory path)"
      TARGET_SPEC=$2
      shift
      ;;
    --target=*) TARGET_SPEC=${1#--target=} ;;
    --) shift; break ;;
    -*) die "unknown option: $1 (see --help)" ;;
    *)
      case $1 in
        *[!a-z0-9-]*|""|-*|*-|*..*) die "invalid skill name: $1" ;;
      esac
      if ! canon=$(resolve_skill "$1"); then
        die "unknown skill: $1 (run --list to see available skills)"
      fi
      if ! is_selected "$canon"; then
        SELECTED="$SELECTED $canon"
      fi
      ;;
  esac
  shift
done

for extra in "$@"; do
  case $extra in
    *[!a-z0-9-]*|""|-*|*-|*..*) die "invalid skill name: $extra" ;;
  esac
  if ! canon=$(resolve_skill "$extra"); then
    die "unknown skill: $extra (run --list to see available skills)"
  fi
  if ! is_selected "$canon"; then
    SELECTED="$SELECTED $canon"
  fi
done

if [ "$DO_LIST" -eq 1 ]; then
  list_skills
  exit 0
fi

if [ "$DO_ALL" -eq 1 ]; then
  [ -z "$SELECTED" ] || die "--all cannot be combined with individual skill names"
  SELECTED=$SKILLS
fi

[ -n "$SELECTED" ] || { usage >&2; die "nothing to install: pass --all or one or more skill names"; }

case $TARGET_SPEC in
  "") die "--target must not be empty" ;;
  cursor) TARGET_DIR="${HOME:?HOME is not set}/.cursor/skills" ;;
  claude) TARGET_DIR="${HOME:?HOME is not set}/.claude/skills" ;;
  codex) TARGET_DIR="${HOME:?HOME is not set}/.codex/skills" ;;
  *) TARGET_DIR=$TARGET_SPEC ;;
esac

if [ -e "$TARGET_DIR" ] && [ ! -d "$TARGET_DIR" ]; then
  die "target exists and is not a directory: $TARGET_DIR"
fi

# Refuse to install into the repository's own skills/ directory.
if [ -d "$TARGET_DIR" ]; then
  target_real=$(CDPATH= cd -- "$TARGET_DIR" && pwd -P)
  [ "$target_real" != "$SRC_ROOT" ] || die "target is the repository's own skills/ directory"
fi

# Check every source folder before copying anything.
for s in $SELECTED; do
  [ -f "$SRC_ROOT/$s/SKILL.md" ] || die "missing source skill: skills/$s/SKILL.md"
done

if [ "$DRY_RUN" -eq 0 ]; then
  mkdir -p -- "$TARGET_DIR" || die "cannot create target directory: $TARGET_DIR"
fi

count=0
for s in $SELECTED; do
  dest="$TARGET_DIR/$s"
  if [ "$DRY_RUN" -eq 1 ]; then
    if [ -e "$dest" ]; then
      printf 'would replace %s -> %s\n' "skills/$s/" "$dest/"
    else
      printf 'would install %s -> %s\n' "skills/$s/" "$dest/"
    fi
  else
    if [ -L "$dest" ]; then
      die "refusing to replace symlink: $dest"
    fi
    if [ -e "$dest" ]; then
      [ -d "$dest" ] || die "destination exists and is not a directory: $dest"
      rm -rf -- "$dest"
    fi
    cp -R -- "$SRC_ROOT/$s" "$TARGET_DIR/" || die "failed to copy $s"
    [ -f "$dest/SKILL.md" ] || die "installed copy is missing SKILL.md: $dest"
    printf 'installed %s -> %s\n' "$s" "$dest/"
  fi
  count=$((count + 1))
done

if [ "$DRY_RUN" -eq 1 ]; then
  printf 'dry run: %s skill(s), target %s (nothing written)\n' "$count" "$TARGET_DIR"
else
  printf 'done: %s skill(s) installed into %s\n' "$count" "$TARGET_DIR"
fi
