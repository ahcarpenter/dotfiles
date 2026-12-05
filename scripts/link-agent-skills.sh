#!/usr/bin/env bash
# Link each skill in the shared skills folder into other agents' skills folders.
#
# Usage: link-agent-skills <shared-skills-dir> <agent-skills-dir>...
#
# Every skill (a folder) in the shared folder gets its own link in each agent
# folder, never the whole folder: an agent folder may also hold skills that do
# not belong to the shared set (Claude's synced/ and .trash/), which other agents
# must not inherit through a folder link.
# A missing entry becomes a link. A real folder identical to the shared skill is
# swapped for a link. A link that already points at the shared skill is left as
# is. Anything else (a differing copy, a link elsewhere, a file) is left alone
# with a warning, so a local edit is never lost. A copy counts as identical only
# if contents, nested links and executable bits all match. Names starting with a dot, and
# synced, are never linked. A missing shared folder is not an error.
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "usage: link-agent-skills <shared-skills-dir> <agent-skills-dir>..." >&2
  exit 2
fi

shared="$1"
shift

say() {
  echo "link-agent-skills: $*"
}

warn() {
  echo "link-agent-skills: warning: $*" >&2
}

if [[ ! -d "$shared" ]]; then
  exit 0
fi
# Logical path: generated links keep the path as given, through any link in it.
shared="$(cd "$shared" && pwd)"

# Executable bits of every kind (owner, group, other), which diff -r ignores.
exec_bits() {
  (
    cd "$1"
    for bit in 100 010 001; do
      find . -type f -perm -"$bit" -exec printf '%s %s\n' "$bit" {} +
    done
  ) | sort
}

# A relative link that leaves the skill points somewhere else once the copy is
# a link in the shared folder, so it must reach the same file from both places.
outside_links_match() {
  local src="$1" dest="$2" root f res
  root="$(readlink -f "$dest")"
  while IFS= read -r -d '' f; do
    res="$(readlink -f "$dest/$f")"
    case "$res" in
      "$root"/*) ;;
      *) [[ "$dest/$f" -ef "$src/$f" ]] || return 1 ;;
    esac
  done < <(cd "$dest" && find . -type l -print0)
}

# True only when $2 holds nothing $1 lacks. diff -r --no-dereference compares
# contents and the text of nested links.
identical() {
  diff -r --no-dereference "$1/" "$2/" >/dev/null 2>&1 &&
    [[ "$(exec_bits "$1")" == "$(exec_bits "$2")" ]] &&
    outside_links_match "$1" "$2"
}

link_one() {
  local src="$1" dest="$2"
  # Same device and inode, not same spelling: on a case-insensitive disk two
  # names can be one folder, and replacing it would link it to itself.
  if [[ -e "$dest" && "$dest" -ef "$src" ]]; then
    return 0
  fi
  if [[ -L "$dest" ]]; then
    warn "'$dest' is a link to somewhere else; leaving it"
  elif [[ ! -e "$dest" ]]; then
    ln -sT "$src" "$dest"
    say "linked '$dest'"
  elif [[ -d "$dest" ]]; then
    if identical "$src" "$dest"; then
      # A private staging folder, so nothing already on disk can be overwritten.
      # -T makes both calls address the exact path: a folder that appears at
      # $dest meanwhile makes ln fail instead of swallowing the link.
      local stage
      stage="$(mktemp -d "$dest.stage.XXXXXX")"
      if mv -T "$dest" "$stage/copy" && ln -sT "$src" "$dest"; then
        rm -rf "$stage"
        say "replaced the identical copy '$dest' with a link"
      elif [[ ! -e "$dest" && ! -L "$dest" ]] && mv -T "$stage/copy" "$dest"; then
        rmdir "$stage"
        warn "could not link '$dest'; kept the copy"
      else
        warn "could not link '$dest'; the copy is at '$stage/copy'"
      fi
    else
      warn "'$dest' differs from '$src'; leaving it"
    fi
  else
    warn "'$dest' is not a folder or link; leaving it"
  fi
}

for target in "$@"; do
  mkdir -p "$target"
  for src in "$shared"/*/; do
    [[ -d "$src" ]] || continue
    src="${src%/}"
    name="$(basename "$src")"
    [[ "$name" == "synced" ]] && continue
    link_one "$src" "$target/$name"
  done
done
