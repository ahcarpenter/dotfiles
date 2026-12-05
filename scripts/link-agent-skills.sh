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
# with a warning, so a local edit is never lost. Names starting with a dot, and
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

link_one() {
  local src="$1" dest="$2"
  if [[ -L "$dest" ]]; then
    if [[ "$(readlink -f "$dest" 2>/dev/null || true)" == "$(readlink -f "$src")" ]]; then
      return 0
    fi
    warn "'$dest' is a link to somewhere else; leaving it"
  elif [[ ! -e "$dest" ]]; then
    ln -s "$src" "$dest"
    say "linked '$dest'"
  elif [[ -d "$dest" ]]; then
    if diff -r "$src" "$dest" >/dev/null 2>&1; then
      # Move aside first so a failed link leaves the copy in place.
      local aside="$dest.replaced-by-link"
      mv "$dest" "$aside"
      ln -s "$src" "$dest"
      rm -rf "$aside"
      say "replaced the identical copy '$dest' with a link"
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
    src="${src%/}"
    name="$(basename "$src")"
    [[ "$name" == "synced" ]] && continue
    link_one "$src" "$target/$name"
  done
done
