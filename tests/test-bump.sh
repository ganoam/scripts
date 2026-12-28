#!/bin/bash
# Agent-generated; human reviewed; output validated.
# Integration test for git-util/bump.sh: fixture is a consumer repo
# with a dependency submodule plus a bare remote for the dep. Runs the
# real script in both invocation modes and checks gitlink, bump commit,
# DEVLOG line, and the never-push contract: the script names the owed
# dep push instead of doing it; the test does the pushing itself.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d /tmp/bump-test.XXXXXX)
trap 'rm -rf "$T"' EXIT
C=$T/consumer; D=$T/dep-seed; S=$C/deps/dep-work
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

pass=0; fail=0
ok()  { pass=$((pass+1)); echo "ok   $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }

# expect <desc> <want-exit> <cmd...>
expect() {
  local desc=$1 want=$2; shift 2
  "$@" >"$T/out" 2>&1; local got=$?
  if [ "$got" = "$want" ]; then ok "$desc"; return; fi
  bad "$desc: exit $got, want $want"; sed 's/^/    /' "$T/out"
}

# expect_grep <desc> <pattern> <want-exit> <cmd...>
# outcome plus a check that the reason matches the pattern.
expect_grep() {
  local desc=$1 pat=$2 want=$3; shift 3
  "$@" >"$T/out" 2>&1; local got=$?
  if [ "$got" = "$want" ] && grep -q -- "$pat" "$T/out"; then ok "$desc"; return; fi
  bad "$desc: exit $got, want $want, pattern '$pat'"; sed 's/^/    /' "$T/out"
}

# check <desc> <cmd...>: pass iff cmd exits 0.
check() { local desc=$1; shift; if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi; }

bump()    { bash "$ROOT/git-util/bump.sh" "$@"; }
gitlink() { git -C "$C" ls-tree HEAD -- deps/dep-work | awk '{print $3}'; }

# --- fixture ------------------------------------------------------
# Seed dep in $D, push to a bare remote, then add the remote (not the
# seed dir) as submodule so the submodule's pushes land on the bare
# remote, like a real dependency setup.
git init -q --bare "$T/dep-origin.git" && git init -q "$D" || exit 1
cd "$D" && git symbolic-ref HEAD refs/heads/master
echo v1 > f.txt; git add f.txt; git commit -qm 'dep init'
git remote add origin "$T/dep-origin.git"; git push -qu origin master

git init -q "$C" && cd "$C" && git symbolic-ref HEAD refs/heads/master
echo r > README.md; git add README.md; git commit -qm 'consumer init'
git -c protocol.file.allow=always submodule add "$T/dep-origin.git" \
  deps/dep-work >/dev/null 2>&1
git commit -qm 'add dep submodule'
printf '# DEVLOG.md\n' > DEVLOG.md; git add DEVLOG.md; git commit -qm devlog

# --- no-arg mode: run inside the dep checkout ---------------------
cd "$S"
echo v2 > f.txt; git add f.txt; git commit -qm 'dep change'
echo v3 > g.txt; git add g.txt; git commit -qm 'dep change 2'
expect_grep 'bump inside dep: names owed push' 'push origin master' 0 bump
check 'gitlink pins new dep HEAD' \
  test "$(gitlink)" = "$(git -C "$S" rev-parse HEAD)"
expect_grep 'bump commit lists dep commits' 'dep change 2' 0 \
  git -C "$C" log -1 --format=%B
expect_grep 'consumer DEVLOG gained bump heading' 'bump dep-work [0-9a-f]*\.\.\.[0-9a-f]* (2 commits)' 0 \
  cat "$C/DEVLOG.md"
check 'bump did not push the dep' \
  test "$(git --git-dir="$T/dep-origin.git" rev-parse refs/heads/master)" \
       != "$(git -C "$S" rev-parse HEAD)"
git -C "$S" push -q
check 'manual push lands dep commits' \
  test "$(git --git-dir="$T/dep-origin.git" rev-parse refs/heads/master)" \
       = "$(git -C "$S" rev-parse HEAD)"

# --- arg mode: dep name from the consumer repo ---------------------
cd "$S" && echo v4 > f.txt && git add f.txt && git commit -qm 'dep change 3'
cd "$C"
expect 'bump by dep name from consumer' 0 bump dep-work
check 'gitlink at v4' test "$(gitlink)" = "$(git -C "$S" rev-parse HEAD)"
git -C "$S" push -q

# --- guards ---------------------------------------------------------
expect 'second bump is a no-op' 0 bump dep-work
cd "$S" && echo v5 > f.txt && git add f.txt && git commit -qm 'dep change 4'
cd "$C"
echo x > README.md; git add README.md
expect 'staged change in consumer: refuses' 1 bump dep-work
git reset -q
expect 'unknown dep name: refuses' 1 bump nope
echo draft >> "$C/DEVLOG.md"
expect 'unstaged DEVLOG edit in consumer: refuses' 1 bump dep-work
git -C "$C" checkout -q DEVLOG.md

# --- dry run ---------------------------------------------------------
cd "$S" && echo v6 > f.txt && git add f.txt && git commit -qm 'dep change 5'
PRELINK=$(gitlink)
expect_grep 'dry run reports the bump' 'dep change 5' 0 bump -n
expect_grep 'dry run names owed push' 'push owed.*push origin master' 0 bump -n
check 'dry run left gitlink unchanged' test "$(gitlink)" = "$PRELINK"
check 'dry run pushed nothing' \
  test "$(git --git-dir="$T/dep-origin.git" rev-parse refs/heads/master)" \
       != "$(git -C "$S" rev-parse HEAD)"
check 'dry run left DEVLOG untouched' \
  test "$(grep -c 'dep change 5' "$C/DEVLOG.md")" = 0

# --- unsplit dep: pin on a side-branch --------------------------------
# Before the dep gains any split marker (the private/mirror fixture
# below), every local or pushed origin branch counts as public-bound:
# a side-branch pin bumps cleanly and the owed-push hint names that
# branch, not the public branch.
cd "$S"
git checkout -qb feat-x && echo fx > fx.txt && git add fx.txt && git commit -qm 'feat x'
cd "$C"
expect_grep 'unsplit dep: bump pins a side-branch sha' 'push origin feat-x' 0 bump dep-work
check 'gitlink at feat-x tip' test "$(gitlink)" = "$(git -C "$S" rev-parse HEAD)"
git -C "$S" push -qu origin feat-x

# --- dep on a private branch ----------------------------------------
# `private` branches off the feat-x tip so the gitlink stays an
# ancestor of the checked shas and the public-branch guard, not the
# "history moved" check, is what refuses them.
# A sha living only on a private branch (pushed to a mirror, never to
# origin) must be refused: the gitlink would dangle publicly. The
# guard checks ancestry of the public branch, so it must also hold
# when private happens to track an origin ref, and for merge commits
# of the public branch into private (publish.sh never replays merges,
# so such a sha can never reach origin).
git init -q --bare "$T/dep-mirror.git"
cd "$S" && git checkout -qb private
echo s > secret.txt; git add secret.txt; git commit -qm 'private dep change'
git remote add mirror "$T/dep-mirror.git"; git push -qu mirror private
expect_grep 'pin to a private-only dep sha: refuses' 'not on public branch' 1 bump
git branch -u origin/master
expect_grep 'private branch tracking origin: still refuses' 'not on public branch' 1 bump
git checkout -q master && echo v7 > f.txt && git add f.txt && git commit -qm 'dep change 6'
git checkout -q private && git merge -q --no-ff master -m 'merge master into private'
expect_grep 'pin to a private-side merge of public: refuses' 'not on public branch' 1 bump

echo
echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
