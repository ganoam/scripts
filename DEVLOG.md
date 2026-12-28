# DEVLOG.md

Agent-maintained.

## 2026-11-20: agent workflow onboarding

- Onboarded this repo onto the shared agent workflow as a dependency repo: no `deps/workflows` submodule of its own, `AGENTS.md` points at the sibling `../workflows` checkout with `~/workspaceconfig/deps/workflows` and the injected plugin copies as fallback chain.

## 2026-11-20: format-diff verifier

- owner: added `util/verify-format-diff.py`, a checker that proves a formatting-only diff contains only rewraps and dash removals and flags everything else as real content changes for review.
  Written to verify the workflows repo's MdStyle sweep; landed here as shared tooling.

## 2026-11-20: parameterize public branch

- `git-util/publish.sh` and `git-hooks/pre-commit` now resolve the public branch via `origin/HEAD` with `master` fallback instead of hardcoding it, so the git-privacy tooling applies on repos whose public branch is `main`.
  `publish.sh` also refuses to run when the resolved local branch is missing, closing a silent no-op that would have advanced `publish-base`.
  `pre-push` was already branch-agnostic (keys on the remote name); the `private` branch name stays fixed by convention.

## 2026-11-22: .gitprivate directory entries

- `.gitprivate` entries naming a directory now cover every path below it (gitignore-style), replacing exact-path-only matching in `git-hooks/pre-commit`, `git-hooks/pre-push`, and `git-util/publish.sh` via a shared `private_filter` helper.
- `publish.sh` fix: the `origin/HEAD` resolution died under `set -e` before the `master` fallback could apply on remotes without `origin/HEAD`; `|| true` restores the intended fallback.
- `pre-push` fix: a private file added and removed inside a single pushed range escaped detection (endpoint diff only); the range check now scans every pushed commit's touched paths (`git log --name-only -m`) and flags transient private content too.
- `tests/test-git-privacy.sh`: new self-contained harness that builds a scratch repo and exercises both hooks and the publisher end to end (15 checks).

## 2026-11-22: bump script

- `git-util/bump.sh` added: automates the tail of a dependency change: commits the consumer's updated gitlink with a message listing the dep's new commits plus a one-line consumer DEVLOG entry.
  The script never pushes: an unpushed public dep branch is allowed and the owed push is named in the next-steps, which keeps pushes in the owner's hands and sidesteps upstream naming quirks (push.default=simple dies on name-mismatched upstreams, and an eager `git push` could send private-branch work to a mirror).
  Both invocation modes: inside the dep checkout (no argument) or by dep name from the consumer repo; `-n`/`--dry-run` reports the owed push, commit message, and DEVLOG append without doing them.
  Pin safety: only a dep sha that can never reach `origin/*` is refused (an unpublished `private`-branch commit would leave the consumer's public side with a dangling gitlink and leak its subjects through the bump message; published copies carry new shas, so the private sha never lands publicly).
- `tests/test-bump.sh`: end-to-end harness (consumer + submodule + bare-remote fixture) covering both modes, the no-op case, the clean-index guard, the dirty-DEVLOG refusal, the never-push contract, dry-run non-mutation, and the private-dep pin refusal (18 checks).
- snippet: `.gitprivate` added so the deferred-items file stays off `origin`.
- snippet: `AGENTS.md` preamble synced to the checkout-chain wording.

## 2026-11-23: hook multiplexers

- `git-hooks/pre-commit` and `git-hooks/pre-push` are now run-parts multiplexers: each saves stdin to a temp file once, then runs every executable in its own `<hook>.d/` (shared guards first, currently `10-git-private`) and then the calling repo's `git-hooks/<hook>.d/` gates; the first nonzero exit aborts the hook.
  The split lets consumer repos add local gates (e.g. workspaceconfig's `pre-push.d/readme-docs`) without forking the shared guards; numeric prefixes set `.d` order.
- `README.md` added: documents the dispatch convention and how consumers add local gates; only `git-hooks/` is covered so far.
- `tests/test-git-privacy.sh` gained repo-local `.d` dispatch checks: local gates run after the shared guards, get the replayed stdin, and can veto the hook.

## 2026-11-23: publish-only public branch

- `git-hooks/pre-commit.d/20-no-public-commit`: new shared guard refusing `git commit` on the resolved public branch (origin/HEAD, `master` fallback), so it can only advance through `git-util/publish.sh`.
  Inert where no `private` branch exists, so consumers without the split commit normally.
  The publisher is unaffected by construction: it advances the branch via `cherry-pick` in a temp worktree, which never runs `pre-commit`.
  Residual: merges and manual cherry-picks on a public-branch checkout bypass `pre-commit`; closing that would need a `commit-msg` gate plus a publisher bypass.
- `tests/test-git-privacy.sh`: the master-side allow-checks now invoke `10-git-private` directly (the new guard refuses every commit on master through the multiplexer); new checks cover the master block, the private pass, and inertness without `private`; the local-gate dispatch checks moved onto `private`.
- `README.md`, `AGENTS.md`: shared-guard inventory updated.

## 2026-11-23: dir restructure

- Renamed the non-contract dirs by domain: `shell/` -> `desktop/` (dwl session scripts and status helpers), `shortcut-menus/` -> `menus/`, `util/verify-format-diff.py` -> `bin/` (lands it on PATH via `sourceme`); `etc/` dropped (stale `dwl.desktop`, superseded by `deps/dwl/dwl.desktop`).
  `git-hooks/`, `git-util/`, `setup/`, `bin/`, `tests/` unchanged: those paths are consumer or PATH contracts.
- Reference updates outside this repo: `deps/dwl/config.h` and `deps/dwl/dwl.desktop` (`shell/` -> `desktop/`), `sourceme` PATH (`shortcut-menus` -> `menus`), workspaceconfig README, workflows docs (`util/` -> `bin/` path).
- `README.md` gained a `## Structure` table mapping each dir to how it is reached.

## 2026-11-23: verify-format-diff runs from any subdir

- `bin/verify-format-diff.py` resolves its location argument (default: cwd, i.e. the repo it is called from) to the enclosing repo's toplevel via `git rev-parse --show-toplevel`: porcelain paths are root-relative, so a call from a subdirectory previously joined them onto the subdir and died in `open()`.
- Same pass on adjacent crashes of the same wrong-basis class: changed submodule gitlinks and untracked directories are skipped with a `== path (skipped: not a regular file)` note (a gitlink's `HEAD:path` is a commit, not a blob; `git show` exited 128), and staged renames diff `HEAD:old` against worktree `new` instead of failing on `HEAD:new`.
- snippet: `README.md` structure table generalized to per-dir roles instead of file lists, so adding a tool needs no table edit.

## 2026-11-23: verify-format-diff checks only checked-in files

- The check now covers only files with a `HEAD` blob: untracked (`??`), newly-added (`A`), and copied (`C`) entries are skipped outright; an untracked file previously diffed against an empty stream and surfaced as a whole-file insertion, which could dump megabytes into the region context.
  Typechanged symlinks join gitlinks in the named non-file skip; deleted and renamed entries still compare against their `HEAD:` blob as before.

## 2026-11-23: mdstyle-scan

- `bin/mdstyle-scan.py` added (committed `b325483`, file marked `Agent-generated`): a read-only MdStyle scanner reporting candidate violations per line: `emdash` (em/en-dashes and `--` surrogates) and `multi` (multiple sentences on one source line); skips code fences, tables, headings, `<!-- name:key:begin -->` generated fences, front matter, and blockquotes.
  Companion to `verify-format-diff.py`: the scanner finds violations in place, the verifier proves a sweep diff changed nothing but format.

## 2026-11-23: provenance marks

- `Agent-maintained` on `DEVLOG.md` and `BACKLOG.md` (which gained its title line to carry the mark), `Agent-generated` on `git-util/setup-git-hooks.sh`.
  Left unmarked by convention: `AGENTS.md` (byte-identical preamble), `.gitprivate` (workflows precedent), and the owner-authored tools (`verify-format-diff.py`, `gen_flist.py`, `screenshot`, `setup/`, `desktop/`, `menus/`).

## 2026-11-23: bump.sh public-branch guard

- Pin safety now requires the pinned sha to be an ancestor of the dep's resolved public branch (origin/HEAD, `master` fallback), replacing the `@{u}` upstream proxy: a `private` branch tracking an origin ref could previously vouch for a sha that can never reach origin.
  The ancestry check also refuses private-side merges of the public branch (publish.sh never replays merges), the shape that put a dangling `deps/workflows` gitlink into the consumer's public history today.
  Owed-push reporting now keys on `origin/<public>..<public>` instead of the checkout's upstream.
- `tests/test-bump.sh`: refusal patterns updated; new checks cover a private branch tracking `origin/*` and a private-side merge pin (20 checks).
- `AGENTS.md`: `bump.sh` description corrected: it never pushes; it names the owed push.

## 2026-11-23: gitlink-public guard

- `git-hooks/pre-commit.d/15-gitlink-public` added: refuses commits staging a submodule gitlink pinned off the dep's public line (ancestor of the local public branch or its `origin/` tracking ref; `origin/HEAD`, `master` fallback), and refuses unverifiable pins outright.
  Trigger: a hand commit in `~/workspaceconfig` swept the private-side merge `c5f4012` into the `deps/scripts` gitlink hours after the same shape hit `deps/workflows`; bump.sh's own guard cannot police commits it does not make.
- `tests/test-git-privacy.sh`: dep-clone fixture plus `--cacheinfo`-staged pins covering public pass, private-sha and private-merge refusal, missing checkout, and inertness without gitlink changes (28 checks).
- `README.md`, `AGENTS.md`: shared-guard inventory updated.

## 2026-11-24: publish.sh applied-detection fix

- `git cherry`'s equivalence set is `private..public`, which empties once the public branch is merged back into `private`; every later run re-planned the whole post-boundary range and re-picked already-published commits.
  First hit in hw-commons: a fresh boundary scan planned the full post-split history and conflicted re-applying a `[deps] bump` twin whose published copy carried a different gitlink sha.
- Replaced with patch-id matching over every commit reachable from the public branch (`git log -p | git patch-id` once, `git show | git patch-id` per candidate); a merged-back copy still counts as published.
  Patches whose published copy was resolved differently cannot patch-id-match and keep their conflict path.
- `tests/test-git-privacy.sh`: publish, merge-back, boundary-reset fixture covering the re-pick regression (32 checks, was 28).
- `recipes/git-privacy.md` in the workflows repo synced (separate commit there).

## 2026-11-24: publish.sh era classification

- Classification moved off the tip's `.gitprivate` snapshot: each commit is judged by its era's list unioned with every later version on the scanned range, so a path private at commit time or made private afterwards never publishes (topo walk, one `git show` per commit).
  Strict era-only would expose commits predating a path's declaration; the union keeps the current list as floor while honoring private windows that since closed.
  A pre-`.gitprivate` commit yields no list (`git show` fails) and contributes nothing to the union.
- `tests/test-git-privacy.sh`: two pre-list fixture commits (also covering the silent `set -e` kill the per-commit lookup caused in hw-commons) and an era fixture covering closed windows and later declarations both directions (35 checks, was 32).
- `recipes/git-privacy.md` in the workflows repo synced (separate commit there).

## 2026-11-24: publish.sh graduation plants

- Entries leaving the era set mark graduations: at the unlist commit's position the run synthesizes one public-branch commit carrying those paths' state at that commit (`[git-privacy] publish <files> from private (<sha>)`, files = the paths actually added, not the removed entries), so a later pick modifying a graduated file diffs on state the public branch actually has instead of conflicting on state it never saw.
  Subsumes the recipe's manual `git show private:<path>` plant step; a hand-planted identical file makes the synthesized commit empty and it skips itself.
- `.gitprivate` entry normalization: trailing slashes are stripped at read time (`priv/` == `priv`), closing the silent un-protection hole where a trailing-slash dir entry matched nothing (found when a `priv/` fixture commit classified public). Applied at all three extraction sites: `publish.sh`, `git-hooks/pre-commit.d/10-git-private`, `git-hooks/pre-push.d/10-git-private`.
- `tests/test-git-privacy.sh`: `priv/` graduation fixture covering the plan marker, the synthesized commit subject, and the modify-diff applying on planted state (39 checks, was 35).
- `recipes/git-privacy.md` in the workflows repo synced (separate commit there).

## 2026-12-19: menus/record

- Stateful wlroots recorder for issue/PR demos: first call drag-picks a slurp region, asks format via `wmenu` (gif = ffmpeg two-pass palette, mp4 = stream remux) and starts `wf-recorder`; second call prompts to store into `~/screen-recordings` or discard.
- A detached watcher stops the capture once the file hits 100M: same store/discard prompt, auto-stores after 10s without an answer.
- Needs `wf-recorder` + `ffmpeg` (apt); not in any `*-deps.yml` yet since the workspaceconfig manifests cover build deps, not runtime tools.

## 2026-12-19: dwl-startup.sh exports DISPLAY

- `dbus-update-activation-environment` now exports `DISPLAY` (defaulted to `:0`, dwl's lazy XWayland socket) next to `WAYLAND_DISPLAY`: dbus/systemd-spawned apps, e.g. nautilus' .desktop file handlers, can now launch X clients. Takes effect on next dwl session start.

## 2026-12-26: menus/bluetooth: real pair path (MX Master 3S)

- `pair` was in the `case` but missing from the menu list, so bonding a new device was unreachable; added.
- `poweron()` now also asserts `pairable on`: BlueZ leaves the controller non-pairable after each power cycle, which made every pair fail regardless.
- `process()` sent one bare verb into the coproc btctl then slept 15s blind.
  Now a `connect` on a `Paired: no` device expands to `pair trust connect` (an MX Master attaches unbonded and stays flaky without the bond); each step reports its verdict via notify-send and the chain stops on failure.
- New `issue()` helper: writes the verb to btctl's socketpair stdin, watches `/tmp/btctl.out` past a marked offset for `succ|fail|removed`, and auto-answers `(yes/no)` agent prompts (just-works confirm, service authorize) that would otherwise hang unanswered on the hidden session.
- `menu=${menu:-wmenu}` fallback added, same convention as `menus/screens`.
- Motivating live state: MX Master 3S `DF:B6:B7:0B:D1:52` showed `Connected: yes`/`Trusted: yes`/`Paired: no` (unbonded attach) and the controller was `Pairable: no`.

## 2026-12-28: gitlink guard relaxed for unsplit deps

- `15-gitlink-public`/`bump.sh` required every dep pin to be an ancestor of the dep's `origin/HEAD` branch, so an unsplit dep pinned on a pushed non-default branch (qmk_firmware's `keymap-zmittag`) was refused even though origin could serve it.
- New `git-util/dep-split.sh` (`dep_is_split`, sourced by both): a dep counts as split when it carries a `private` branch locally or on any remote, a `mirror` remote, or a `.gitprivate` committed on any ref, staged, or sitting in the worktree.
- Split deps keep the strict public-branch check; unsplit deps pass any pin on a local or remote-tracking branch (`for-each-ref --contains` over `refs/heads refs/remotes`; `branch --contains` counts a detached HEAD, a false positive). A sha on no branch at all still refuses.
- `bump.sh` resolves the public-bound line to the dep's checked-out branch for unsplit deps, so the owed-push hint names the branch actually pinned; skipped when the named branch is absent (detached checkout).
- `tests/test-bump.sh` + `tests/test-git-privacy.sh` gained unsplit-dep coverage (side-branch pin accepted, branchless sha refused, private branching off the side-branch tip); 22 + 42 checks green.

## 2026-12-28: ensure_tool <name>_cleanup convention

- `setup/lib.sh`: a failed `install_fn` could leave the artifact its `tool_check` keys on (qmk's venv console script exists from `pip install` before the later submodule/compile steps failed), making the next run report "already present" and skip the unfinished install.
- `ensure_tool` now calls `${name}_cleanup` on install failure when the tool declares one; the tool removes its own detection artifact so a retry actually re-runs. First user: `qmk_cleanup` in workspaceconfig's `bootstrap.sh`.
