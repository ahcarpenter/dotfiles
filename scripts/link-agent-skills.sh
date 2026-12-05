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
# Fails if any scan fails, so a broken inventory never reads as "no difference".
exec_bits() {
  (
    cd "$1" || exit 1
    for bit in 100 010 001; do
      find . -type f -perm -"$bit" -exec printf '%s %s\n' "$bit" {} + || exit 1
    done
  ) | sort
}

# Checks each nested link of $1 against the same path in $2. A link inside the
# skill must resolve to the same relative path on both sides. A link that leaves
# the skill points somewhere else once the copy is a link in the shared folder,
# so it must reach the same object from both places.
links_agree() {
  local a="$1" b="$2" root_a root_b f res_a res_b
  root_a="$(readlink -f "$a")" || return 1
  root_b="$(readlink -f "$b")" || return 1
  (cd "$a" && find . -type l -print0) | {
    while IFS= read -r -d '' f; do
      res_a="$(readlink -f "$a/$f")" || exit 1
      res_b="$(readlink -f "$b/$f")" || exit 1
      case "$res_a" in
        "$root_a"/*)
          [[ "$res_b" == "$root_b"/* && "${res_a#"$root_a"/}" == "${res_b#"$root_b"/}" ]] || exit 1 ;;
        *)
          [[ "$a/$f" -ef "$b/$f" ]] || exit 1 ;;
      esac
    done
  }
}

# True only when $2 holds nothing $1 lacks. diff -r --no-dereference compares
# contents and the text of nested links; any failed check counts as different.
identical() {
  local bits_a bits_b
  diff -r --no-dereference "$1/" "$2/" >/dev/null 2>&1 || return 1
  bits_a="$(exec_bits "$1")" || return 1
  bits_b="$(exec_bits "$2")" || return 1
  [[ "$bits_a" == "$bits_b" ]] || return 1
  links_agree "$1" "$2" && links_agree "$2" "$1"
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
    if ln -sT "$src" "$dest"; then
      say "linked '$dest'"
    else
      warn "could not link '$dest'; leaving it"
    fi
  elif [[ -d "$dest" ]]; then
    if identical "$src" "$dest"; then
      # A private staging folder, so nothing already on disk can be overwritten.
      # -T makes both calls address the exact path: a folder that appears at
      # $dest meanwhile makes ln fail instead of swallowing the link.
      local stage
      stage="$(mktemp -d "$dest.stage.XXXXXX")"
      if ! mv -T "$dest" "$stage/copy"; then
        # Nothing was staged, so the copy is still at $dest.
        rmdir "$stage" 2>/dev/null || true
        warn "could not move '$dest' aside; leaving it"
      elif ln -sT "$src" "$dest"; then
        rm -rf "$stage"
        say "replaced the identical copy '$dest' with a link"
      else
        # -n never overwrites something that arrived at $dest meanwhile; judge
        # by whether the copy left staging, since mv's status for a skip varies.
        mv -nT "$stage/copy" "$dest" 2>/dev/null || true
        if [[ -e "$stage/copy" ]]; then
          warn "could not link '$dest'; something else is there, the copy is at '$stage/copy'"
        else
          rmdir "$stage"
          warn "could not link '$dest'; kept the copy"
        fi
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
