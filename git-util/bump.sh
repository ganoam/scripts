#!/bin/bash
# Agent-generated; human reviewed; output verified.
# Tail of a dependency change: update the consumer repo's gitlink
# and commit the bump there. The dep's pin must already resolve on
# its public remote; this script never pushes, it names what to push.
# The bump commit lists
# the dep's commits since the previous pin; a one-line DEVLOG entry
# summarizing them rides in the same commit.
#
# Usage:
#   bump.sh [-n]       inside a dependency checkout: bumps this dep
#   bump.sh [-n] <dep> in the consumer repo: <dep> is a submodule path
#                      or its basename (scripts -> deps/scripts)
#   -n, --dry-run      report the bump without doing it
set -e

dry=0
case "${1:-}" in -n|--dry-run) dry=1; shift ;; esac

die() { echo "bump: $*" >&2; exit 1; }

if [ $# -ge 1 ]; then
  consumer=$(git rev-parse --show-toplevel) || die "not inside a repo"
  dep_path=$(
    # run in the consumer; .gitmodules is INI: *.path = submodule paths
    git -C "$consumer" config -f .gitmodules --get-regexp '\.path$' |
    # d = dep arg; $2 = path value; keep exact or basename match
    awk -v d="$1" '$2 == d || $2 ~ "/" d "$" {print $2; exit}'
  )
  [ -n "$dep_path" ] || die "'$1' is not a submodule of $consumer"
  dep=$consumer/$dep_path
else
  dep=$(git rev-parse --show-toplevel) || die "not inside a repo"
  consumer=$(git -C "$dep" rev-parse --show-superproject-working-tree 2>/dev/null || true)
  [ -n "$consumer" ] || die "$dep is not a submodule checkout"
  dep_path=$(realpath --relative-to="$consumer" "$dep")
fi
name=$(basename "$dep_path")

# dep_is_split lives in dep-split.sh, shared with the pre-commit
# gitlink guard so both apply one predicate.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/dep-split.sh"

# The dep's public-bound branch: for a dep in the split its public
# branch (origin/HEAD, master fallback); for an unsplit dep the
# checkout's own branch, since every branch there is public-bound
# (origin/HEAD fallback when detached). Used by the reachability
# guard below and to name the owed push in the next-steps.
if dep_is_split "$dep"; then
  public=$(git -C "$dep" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || true)
  public=${public#origin/}; public=${public:-master}
else
  public=$(git -C "$dep" symbolic-ref --quiet --short HEAD 2>/dev/null || true)
  if [ -z "$public" ]; then
    public=$(git -C "$dep" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || true)
    public=${public#origin/}; public=${public:-master}
  fi
fi

# Pin bookkeeping: what the consumer records vs the dep's HEAD.
new=$(git -C "$dep" rev-parse HEAD)
old=$(git -C "$consumer" ls-tree HEAD -- "$dep_path" | awk '{print $3}')
[ -n "$old" ] || die "$dep_path is not pinned in the consumer HEAD"
[ "$old" != "$new" ] || { echo "bump: $dep_path already at $new"; exit 0; }
git -C "$dep" merge-base --is-ancestor "$old" "$new" \
  || die "$dep_path history moved ($old not an ancestor); bump manually"

# Keep the bump commit clean: only the gitlink and DEVLOG may land in it.
[ -z "$(git -C "$consumer" diff --cached --name-only)" ] \
  || die "consumer index not clean; commit or unstage first"
# Unstaged DEVLOG.md edits would ride into the bump commit via
# `git add DEVLOG.md`; refuse unless the file is clean or brand-new.
dirty=$(git -C "$consumer" status --porcelain -- DEVLOG.md | grep -v '^??' || true)
[ -z "$dirty" ] || die "consumer DEVLOG.md has uncommitted changes; commit them first"
[ -z "$(git -C "$dep" status --porcelain)" ] \
  || echo "bump: warning: $dep_path checkout is dirty; pin covers HEAD only"

log=$(git -C "$dep" log --format='  %h %s' "$old..$new")
n=$(echo "$log" | wc -l); c=commits; [ "$n" = 1 ] && c=commit

msg="[deps] bump $name

$dep_path <- ${old:0:8}..${new:0:8}:
$log"

# DEVLOG: a bare heading, date + name + count. No bullet, no commit
# list: the bump commit message itself carries it (house rule: hashes
# and transcripts belong to git log, not to DEVLOG).
entry=$(printf '\n## %s: bump %s %s...%s (%s %s)\n' \
  "$(date +%F)" "$name" "${old:0:8}" "${new:0:8}" "$n" "$c")

if [ "$dry" = 1 ]; then
  echo "dry run: would bump $dep_path (${old:0:8} -> ${new:0:8}, $n $c)"
  up=$(git -C "$dep" rev-list --count "origin/$public..$public" 2>/dev/null || true)
  echo "  push owed: ${up:-unknown}; git -C $dep push origin $public"
  echo "  commit message:"
  echo "$msg" | sed 's/^/    /'
  echo "  DEVLOG append:"
  echo "$entry" | sed 's/^/    /'
  if dep_is_split "$dep"; then
    if git -C "$dep" merge-base --is-ancestor "$new" "$public" 2>/dev/null; then
      echo "  pin: on public branch '$public'"
    else
      echo "  pin: not on public branch '$public' (merge or publish there first)"
    fi
  elif [ -n "$(git -C "$dep" for-each-ref --contains="$new" refs/heads refs/remotes 2>/dev/null)" ]; then
    echo "  pin: on a public-bound branch"
  else
    echo "  pin: on no branch of the dep (push or check out a branch first)"
  fi
  exit 0
fi

# The pin must sit on a public-bound line by the time the consumer
# is pushed: a sha living only on a private branch or mirror leaves
# the consumer's public side with a dangling gitlink and leaks
# private subjects via the bump message. For a dep in the split,
# publish.sh replays side-line patches under new shas (merges of
# the public branch into private included), so such a sha can never
# reach origin: the only public-bound line is the public branch
# itself, and ancestry of it (not the checkout's upstream) keeps
# that true no matter which branch the dep checkout is on. For an
# unsplit dep every local or pushed branch is public-bound, so any
# branch containing the pin counts. An unpushed tip passes in both
# modes: the owed push is named in the next-steps.
if dep_is_split "$dep"; then
  git -C "$dep" rev-parse --verify --quiet "$public" >/dev/null \
    || die "$dep: no local public branch '$public'"
  git -C "$dep" merge-base --is-ancestor "$new" "$public" \
    || die "$dep_path: $new is not on public branch '$public'; merge or publish it there first"
else
  [ -n "$(git -C "$dep" for-each-ref --contains="$new" refs/heads refs/remotes 2>/dev/null)" ] \
    || die "$dep_path: $new sits on no branch of $dep; push it or check out a branch first"
fi

{
  [ -f "$consumer/DEVLOG.md" ] || printf '# DEVLOG.md\n'
  printf '%s' "$entry"
} >> "$consumer/DEVLOG.md"

git -C "$consumer" add "$dep_path" DEVLOG.md
git -C "$consumer" commit -m "$msg"
echo "bump: $dep_path -> $new"
# Name the owed dep push: the pin sits on a public-bound branch, so
# the consumer needs that branch's tip on origin. Skipped when the
# named branch does not exist locally (detached unsplit checkout).
if git -C "$dep" rev-parse --verify --quiet "$public" >/dev/null; then
  up=$(git -C "$dep" rev-list --count "origin/$public..$public" 2>/dev/null || true)
  if [ "$up" != 0 ]; then
    echo "next: git -C $dep push origin $public  # ${up:-unpushed} dep commit(s)"
  fi
fi
echo "next: git -C $consumer push"
