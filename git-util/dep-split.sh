#!/bin/bash
# dep_is_split <dir>: does the dep run the public/private split?
# Signals: a `private` branch (local or pushed to any remote, so a
# dep cloned without a local checkout is still recognised), a
# `mirror` remote, or a .gitprivate committed on any branch (not
# only HEAD, so a dep checked out on its public branch is still
# recognised), staged, or sitting in the worktree.
# Sourced, not executed: shared by git-hooks/pre-commit.d/
# 15-gitlink-public and git-util/bump.sh so both apply one
# predicate to staged/pinned gitlinks.
dep_is_split() {
  git -C "$1" rev-parse --verify --quiet refs/heads/private >/dev/null && return 0
  [ -n "$(git -C "$1" for-each-ref 'refs/remotes/*/private' 2>/dev/null)" ] && return 0
  git -C "$1" remote | grep -qx mirror && return 0
  [ -n "$(git -C "$1" rev-list --all -1 -- .gitprivate 2>/dev/null)" ] && return 0
  git -C "$1" ls-files --error-unmatch -- .gitprivate >/dev/null 2>&1 && return 0
  [ -e "$1/.gitprivate" ] && return 0
  return 1
}
