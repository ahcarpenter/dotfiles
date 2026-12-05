#!/usr/bin/env bash
# Tests link-agent-skills against sample folders in a temporary directory.
#
# Usage: test-link-agent-skills.sh <path to link-agent-skills>
set -euo pipefail

link="$1"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failures=0

fail() {
  echo "FAIL: $*" >&2
  failures=$((failures + 1))
}

shared="$work/agents/skills"
target="$work/claude/skills"
mkdir -p "$shared" "$target"
for s in alpha beta gamma delta epsilon; do
  mkdir -p "$shared/$s"
  echo "# $s" >"$shared/$s/SKILL.md"
done
mkdir -p "$shared/.hidden" "$shared/synced"
echo plain-file >"$shared/README.md"

# alpha: missing. beta: identical copy. gamma: differing copy.
# delta: already linked. epsilon: link to somewhere else.
cp -r "$shared/beta" "$target/beta"
cp -r "$shared/gamma" "$target/gamma"
echo "local edit" >>"$target/gamma/SKILL.md"
ln -s "$shared/delta" "$target/delta"
mkdir -p "$work/elsewhere"
ln -s "$work/elsewhere" "$target/epsilon"
# Claude-owned folders that must survive untouched.
mkdir -p "$target/synced/abc" "$target/.trash/old"
echo mine >"$target/synced/abc/SKILL.md"

"$link" "$shared" "$target" >"$work/out" 2>"$work/err" || fail "first run did not exit 0"

for s in alpha beta delta; do
  [[ -L "$target/$s" ]] || fail "$s is not a link"
  [[ "$(readlink -f "$target/$s")" == "$(readlink -f "$shared/$s")" ]] || fail "$s does not point at the shared skill"
done
[[ ! -e "$target/beta.replaced-by-link" ]] || fail "identical copy left behind"
[[ -d "$target/gamma" && ! -L "$target/gamma" ]] || fail "differing copy was replaced"
grep -q "local edit" "$target/gamma/SKILL.md" || fail "differing copy lost its edit"
grep -q "differs" "$work/err" || fail "differing copy gave no warning"
[[ "$(readlink "$target/epsilon")" == "$work/elsewhere" ]] || fail "link elsewhere was changed"
grep -q "link to somewhere else" "$work/err" || fail "link elsewhere gave no warning"
[[ ! -e "$target/.hidden" ]] || fail "dot folder was linked"
[[ ! -L "$target/synced" && -f "$target/synced/abc/SKILL.md" ]] || fail "synced was touched or linked"
[[ -d "$target/.trash/old" ]] || fail ".trash was touched"
[[ ! -e "$target/README.md" ]] || fail "a plain file was linked"

# A second run changes nothing.
ls -la "$target" >"$work/before"
"$link" "$shared" "$target" >"$work/out2" 2>/dev/null
ls -la "$target" >"$work/after"
cmp -s "$work/before" "$work/after" || fail "second run changed the folder"
[[ ! -s "$work/out2" ]] || fail "second run reported changes"

# Several targets, and a target folder that does not exist yet.
"$link" "$shared" "$work/grok/skills" "$work/other/skills" >/dev/null 2>&1
for t in grok other; do
  [[ -L "$work/$t/skills/alpha" ]] || fail "$t did not get a link"
done

# A missing shared folder is not an error.
"$link" "$work/none" "$work/x/skills" >/dev/null 2>&1 || fail "missing shared folder did not exit 0"

if [[ $failures -gt 0 ]]; then
  echo "$failures failure(s)" >&2
  exit 1
fi
echo "all link-agent-skills tests passed"
