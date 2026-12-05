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
shared="$(cd "$shared" && pwd -P)"

# Describes what diff -r cannot see: nested links and executable bits.
manifest() {
  (
    cd "$1"
    find . -type l -exec sh -c 'for f; do printf "L %s %s\n" "$f" "$(readlink "$f")"; done' _ {} +
    find . -type f -perm -u+x -exec printf 'X %s\n' {} +
  ) | sort
}

# True only when $2 holds nothing $1 lacks: same contents, links and exec bits.
identical() {
  diff -r --no-dereference "$1/" "$2/" >/dev/null 2>&1 &&
    [[ "$(manifest "$1")" == "$(manifest "$2")" ]]
}

link_one() {
  local src="$1" dest="$2"
  # Same object: already linked, or one folder is an alias of the other.
  # Replacing it would turn the only copy into a link to itself.
  if [[ -e "$dest" && "$(readlink -f "$dest")" == "$(readlink -f "$src")" ]]; then
    return 0
  fi
  if [[ -L "$dest" ]]; then
    warn "'$dest' is a link to somewhere else; leaving it"
  elif [[ ! -e "$dest" ]]; then
    ln -sn "$src" "$dest"
    say "linked '$dest'"
  elif [[ -d "$dest" ]]; then
    if identical "$src" "$dest"; then
      # A private staging folder, so nothing already on disk can be overwritten,
      # and the copy goes back if linking fails.
      local stage
      stage="$(mktemp -d "$dest.stage.XXXXXX")"
      if mv "$dest" "$stage/copy" && ln -sn "$src" "$dest"; then
        rm -rf "$stage"
        say "replaced the identical copy '$dest' with a link"
      else
        [[ -e "$dest" || -L "$dest" ]] || mv "$stage/copy" "$dest"
        rmdir "$stage" 2>/dev/null || true
        warn "could not link '$dest'; kept the copy"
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
