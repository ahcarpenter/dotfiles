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
# Claude-owned folders that must survive untouched. synced is identical to the
# shared one, so only the exclusion keeps it from being replaced.
mkdir -p "$target/.trash/old" "$shared/synced/abc"
echo mine >"$shared/synced/abc/SKILL.md"
cp -r "$shared/synced" "$target/synced"
# A leftover folder where a naive staging name would land.
mkdir -p "$target/beta.replaced-by-link"
echo keep >"$target/beta.replaced-by-link/file"

"$link" "$shared" "$target" >"$work/out" 2>"$work/err" || fail "first run did not exit 0"

for s in alpha beta delta; do
  [[ -L "$target/$s" ]] || fail "$s is not a link"
  [[ "$(readlink -f "$target/$s")" == "$(readlink -f "$shared/$s")" ]] || fail "$s does not point at the shared skill"
done
[[ "$(cat "$target/beta.replaced-by-link/file")" == keep ]] || fail "unrelated folder at the old staging name was lost"
[[ -z "$(find "$target" -maxdepth 1 -name '*.stage.*')" ]] || fail "staging folder left behind"
[[ -d "$target/gamma" && ! -L "$target/gamma" ]] || fail "differing copy was replaced"
grep -q "local edit" "$target/gamma/SKILL.md" || fail "differing copy lost its edit"
grep -q "differs" "$work/err" || fail "differing copy gave no warning"
[[ "$(readlink "$target/epsilon")" == "$work/elsewhere" ]] || fail "link elsewhere was changed"
grep -q "link to somewhere else" "$work/err" || fail "link elsewhere gave no warning"
[[ ! -e "$target/.hidden" ]] || fail "dot folder was linked"
[[ ! -L "$target/synced" && -f "$target/synced/abc/SKILL.md" ]] || fail "synced was touched or linked"
[[ -d "$target/.trash/old" ]] || fail ".trash was touched"
[[ ! -e "$target/README.md" ]] || fail "a plain file was linked"

# Copies that differ only in an executable bit or a nested link are kept.
mkdir -p "$shared/zeta" "$shared/eta"
echo run >"$shared/zeta/run.sh"; chmod 644 "$shared/zeta/run.sh"
echo x >"$shared/eta/SKILL.md"; ln -s SKILL.md "$shared/eta/alias"
cp -R "$shared/zeta" "$target/zeta"; chmod 755 "$target/zeta/run.sh"
cp -R "$shared/eta" "$target/eta"; rm "$target/eta/alias"; ln -s elsewhere "$target/eta/alias"
"$link" "$shared" "$target" >/dev/null 2>"$work/err2"
for s in zeta eta; do
  [[ -d "$target/$s" && ! -L "$target/$s" ]] || fail "$s copy with a local difference was replaced"
done
[[ -x "$target/zeta/run.sh" ]] || fail "executable bit lost"

# Group and other execute bits count too.
mkdir -p "$shared/theta"; echo run >"$shared/theta/run.sh"; chmod 700 "$shared/theta/run.sh"
cp -R "$shared/theta" "$target/theta"; chmod 701 "$target/theta/run.sh"
# A relative link that leaves the skill resolves differently from the shared folder.
echo one >"$work/agents/outside.txt"; echo one >"$work/claude/outside.txt"
mkdir -p "$shared/iota"; ln -s ../../outside.txt "$shared/iota/ref"
cp -R "$shared/iota" "$target/iota"
"$link" "$shared" "$target" >/dev/null 2>&1
[[ -d "$target/theta" && ! -L "$target/theta" ]] || fail "copy differing in another execute bit was replaced"
[[ -d "$target/iota" && ! -L "$target/iota" ]] || fail "copy with an outside link resolving elsewhere was replaced"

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

# A target folder that is a link to the shared folder is left intact.
mkdir -p "$work/alias-home"
ln -s "$shared" "$work/alias-home/skills"
"$link" "$shared" "$work/alias-home/skills" >/dev/null 2>&1 || fail "aliased target did not exit 0"
for s in alpha beta; do
  [[ -f "$shared/$s/SKILL.md" && ! -L "$shared/$s" ]] || fail "aliased target turned shared $s into a link"
done

# On a case-insensitive disk a differently spelled target is the same folder.
upper="$work/AGENTS/SKILLS"
if [[ -d "$upper" ]]; then
  "$link" "$shared" "$upper" >/dev/null 2>&1 || fail "differently spelled target did not exit 0"
  [[ -f "$shared/alpha/SKILL.md" && ! -L "$shared/alpha" ]] || fail "differently spelled target turned shared alpha into a link"
fi

# A shared skill that links back to the target's real folder is not looped.
mkdir -p "$work/s2" "$work/t2/skills/loop"
echo real >"$work/t2/skills/loop/SKILL.md"
ln -s "$work/t2/skills/loop" "$work/s2/loop"
"$link" "$work/s2" "$work/t2/skills" >/dev/null 2>&1 || fail "back-link did not exit 0"
[[ -f "$work/t2/skills/loop/SKILL.md" && ! -L "$work/t2/skills/loop" ]] || fail "back-linked skill became a loop"

# A shared folder with no skills makes no link, not one named *.
mkdir -p "$work/empty"
"$link" "$work/empty" "$work/e/skills" >/dev/null 2>&1 || fail "empty shared folder did not exit 0"
[[ -z "$(ls -A "$work/e/skills")" ]] || fail "empty shared folder produced entries"

# Generated links keep the shared path as given, not its resolved form.
mkdir -p "$work/real-agents"; mkdir "$work/real-agents/skills" "$work/real-agents/skills/one"
ln -s real-agents "$work/agents-link"
"$link" "$work/agents-link/skills" "$work/stable/skills" >/dev/null 2>&1
[[ "$(readlink "$work/stable/skills/one")" == "$work/agents-link/skills/one" ]] || fail "link did not keep the shared path as given"

# If linking fails, the identical copy is put back and nothing is left staged.
mkdir -p "$work/s3/one" "$work/t3/skills/one"
printf 'x' >"$work/s3/one/f"; printf 'x' >"$work/t3/skills/one/f"
# An exported function beats the linker's own PATH, so ln fails inside it.
# shellcheck disable=SC2329 # called by the linker through export -f
ln() { return 1; }
export -f ln
"$link" "$work/s3" "$work/t3/skills" >/dev/null 2>&1 || fail "failed link did not exit 0"
unset -f ln
[[ -f "$work/t3/skills/one/f" && ! -L "$work/t3/skills/one" ]] || fail "copy not restored after a failed link"
[[ -z "$(find "$work/t3/skills" -maxdepth 1 -name '*.stage.*')" ]] || fail "staging left after a failed link"

# If something arrives at the path during recovery, it is not overwritten and
# the copy stays at the staged path the warning names.
mkdir -p "$work/s4/one" "$work/t4/skills/one"
printf 'x' >"$work/s4/one/f"; printf 'x' >"$work/t4/skills/one/f"
# shellcheck disable=SC2329 # called by the linker through export -f
ln() { mkdir "${@: -1}"; return 1; }
export -f ln
"$link" "$work/s4" "$work/t4/skills" >/dev/null 2>"$work/err4" || fail "recovery conflict did not exit 0"
unset -f ln
[[ -d "$work/t4/skills/one" && -z "$(ls -A "$work/t4/skills/one")" ]] || fail "folder that arrived during recovery was overwritten"
staged="$(find "$work/t4/skills" -maxdepth 3 -path '*.stage.*/copy/f')"
[[ -n "$staged" ]] || fail "copy was lost when recovery found the path taken"
grep -q "the copy is at" "$work/err4" || fail "recovery conflict did not name where the copy is"

# If the copy cannot be moved aside, it stays in place and nothing is left staged.
mkdir -p "$work/s5/one" "$work/t5/skills/one"
printf 'x' >"$work/s5/one/f"; printf 'x' >"$work/t5/skills/one/f"
# shellcheck disable=SC2329 # called by the linker through export -f
mv() { return 1; }
export -f mv
"$link" "$work/s5" "$work/t5/skills" >/dev/null 2>"$work/err5" || fail "failed move did not exit 0"
unset -f mv
[[ -f "$work/t5/skills/one/f" && ! -L "$work/t5/skills/one" ]] || fail "copy changed after a failed move"
[[ -z "$(find "$work/t5/skills" -maxdepth 1 -name '*.stage.*')" ]] || fail "staging left after a failed move"
grep -q "could not move" "$work/err5" || fail "failed move reported a staged copy that never existed"

# A nested link that resolves inside the Claude copy but outside the shared
# skill is a different skill, from either side.
mkdir -p "$work/s6/two" "$work/t6/skills/two"
echo a >"$work/s6/two/SKILL.md"; echo a >"$work/t6/skills/two/SKILL.md"
echo out >"$work/s6/out.txt"
ln -s ../out.txt "$work/s6/two/ref"; ln -s ../out.txt "$work/t6/skills/two/ref"
echo mine >"$work/t6/out.txt"
"$link" "$work/s6" "$work/t6/skills" >/dev/null 2>&1
[[ -d "$work/t6/skills/two" && ! -L "$work/t6/skills/two" ]] || fail "copy whose outside link reaches another file was replaced"

# The same link text can stay inside the Claude copy but leave the shared skill.
mkdir -p "$work/x/shared/four" "$work/x/claude/four"
echo a >"$work/x/shared/four/SKILL.md"; echo a >"$work/x/claude/four/SKILL.md"
ln -s ../../claude/four/SKILL.md "$work/x/shared/four/ref"
ln -s ../../claude/four/SKILL.md "$work/x/claude/four/ref"
"$link" "$work/x/shared" "$work/x/claude" >/dev/null 2>&1
[[ -d "$work/x/claude/four" && ! -L "$work/x/claude/four" ]] || fail "copy whose link only resolves inside itself was replaced"

# A failed inventory is treated as different, never as a match. Each stub fails
# one kind of scan only, so the other scan cannot hide the gap.
for scan in perm link; do
  case "$scan" in
    perm) pattern='*-perm*' ;;
    link) pattern='*-type l*' ;;
  esac
  mkdir -p "$work/s7$scan/three" "$work/t7$scan/skills/three"
  echo a >"$work/s7$scan/three/SKILL.md"; echo a >"$work/t7$scan/skills/three/SKILL.md"
  PATTERN="$pattern" bash -c 'find() { case "$*" in $PATTERN) return 1 ;; esac; command find "$@"; }; export -f find; exec "$0" "$@"' \
    "$link" "$work/s7$scan" "$work/t7$scan/skills" >/dev/null 2>&1 || fail "failed $scan scan did not exit 0"
  [[ -d "$work/t7$scan/skills/three" && ! -L "$work/t7$scan/skills/three" ]] || fail "copy was replaced although the $scan scan failed"
done

# A missing shared folder is not an error.
"$link" "$work/none" "$work/x/skills" >/dev/null 2>&1 || fail "missing shared folder did not exit 0"

if [[ $failures -gt 0 ]]; then
  echo "$failures failure(s)" >&2
  exit 1
fi
echo "all link-agent-skills tests passed"
