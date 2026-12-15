# 018-code-privacy-enforce: Tasks

**PRD**: [2026-05-05-018-code-privacy-enforce-prd.md](2026-05-05-018-code-privacy-enforce-prd.md)
**Tech design (Part B)**: [2026-11-26-018-code-privacy-enforce-tech-design.md](2026-11-26-018-code-privacy-enforce-tech-design.md)

Part A: a shareability (sanitization) step in the planning commands.
Part B: a per-repository privacy policy (`.git/embo/privacy-policy.conf`,
never committed) enforced at three layers that share
`plugin/lib/privacy-policy-lib.sh`: installed git hooks
(`plugin/githooks/`, fail closed), the Claude Code hook
`plugin/hooks/privacy-guard.sh` (fails open on its own errors), and
`plugin/bin/embo-deliver`; commands reach the library through
`plugin/bin/embo-privacy`. Committed on `feat/018-privacy-enforce`
(`303126d`, `a0ae994`, `d7450e9`), not pushed; merged into the
dogfood branch the installed embo reads.

## Facts to keep

- Fail-closed applies only to the real git hooks; the Claude Code hook
  and `embo-deliver` fail open on their own internal errors, matching
  house convention. Never make the three layers symmetric.
- A missing or unparseable policy never blocks, at any layer (FR-7) —
  the one deliberate silent-allow exception.
- `gcl_push_targets` stays a pure command-line parser with no live git
  calls; URL resolution belongs in `ppl_check_push`.
- No output ever prints the matched text — file, check name and line
  number only (author-email findings name the identity source).
- A Claude Code hook must judge a `git -C <dir>` command in `<dir>`, not
  in the session folder: the session folder may have no policy, or not
  be a repository at all.
- Commit messages in this repo are passed with `git commit -F <file>`,
  and PR bodies may come from `--body-file`; the agent-layer text check
  must read those files, not only `-m`/`--title`/`--body` text.
- Part B tests build their fixture repos under the project's ignored
  `tmp/`, not the system temp folder, and set `GIT_CEILING_DIRECTORIES`
  to the fixture root so git never finds the embo repo above a fixture.
- Test sources never hold a whole secret, hash or home path: fixtures
  assemble them from two pieces at run time, so neither outside
  scanners nor this checker flag embo's own test files.
- Keep fork-heavy tests small: a 206-commit history-scan fixture hung
  inside the macOS process-creation call; the scan's progress interval
  (`PPL_SCAN_PROGRESS_EVERY`) is a setting so the test needs 12 commits.
- In Bash, `VAR="$(cmd)"` as a function's last line makes the function
  return `cmd`'s status — end such functions with `return 0`.
- Bash 3.2 errors on an empty array under `set -u`, so every array use
  is guarded by a length check first.
- Installed git hooks run their own copy of the library: after a library
  change `hook-state` reports `changed` until `install-hooks` runs again.
- A push address that uses an SSH host alias (`alias:owner/repo`) is
  "not GitHub" to the checker, so visibility is unknown; a declared
  `visibility` then only adds a report-only note to every push.
- A `never-publish` path that git already tracks only produces
  report-only notes; check `git ls-files` before listing a path, never
  copy a list from a description of "ignored" files.
- Live checks without switching the installed plugin: `claude -p ...
  --plugin-dir ./plugin`. Headless permissions refuse `cd`, so target
  fixtures with `git -C` / `embo-privacy -C`.

## Decisions

- FR-13's history scan is a separate `/embo:privacy-scan` command, so it
  never runs as a side effect of another workflow step (user decision).
- One function, `ppl_hook_state`, answers "are the hooks installed and
  unchanged"; every re-check moment in PRD Story 5 calls it.
- `embo-deliver` checks the message and PR/release text before any git
  change, so a refusal never leaves a half-done delivery.

## Done

- [X] 1.0–3.0 Part A: the PRD, tech-design and impl commands each carry a
  sanitization step.
- [X] 4.0 PRD reconciled with the `docs/018-local-policy` branch (zero
  diff); Part B tech design written.
- [X] 5.0 Library core: worktree-safe policy path, a fenced-block parser
  that never blocks or echoes entries, cache/marker/allow-list files.
- [X] 6.0 Commit check: never-publish paths, secret formats, private
  terms, home paths, commit hashes (report unless `block`), author
  address; NFR-1 median about 150 ms on 3000 files.
- [X] 7.0 Push check: resolved push URL against allowed remotes, live
  visibility and fork-of-public via `gh` (15-minute cache, time limit),
  every commit sent plus message text, once-per-push pass markers; one
  refusal per push confirmed live (NFR-3).
- [X] 8.0 Allow-list by line fingerprint with logging and a 50-entry
  cap; `.gitignore` disclosure check with `--fix`.
- [X] 10.0 `gcl_push_info` structured push parser; `gcl_push_targets`
  unchanged.
- [X] 11.0 `privacy-guard.sh`: checks agent commits, pushes and `gh`
  publishing in the repository each command acts on; refuses bypasses
  (`--no-verify`, hooks-path changes, disallowed remotes, `gh api`
  writes, curl to host APIs); `/embo:git` passes text by file.
- [X] 12.0 `embo-deliver` privacy gates before each step (exit 10).
- [X] 14.0 `/embo:privacy-scan`: full-hash findings for the session
  only, "N findings in M of K commits scanned", purge advice; run live.
- [X] Story 9 (hooks) and 13 (reports) are built and tested except the
  open items below. Results: library 288, hook 72, embo-deliver 40 + 120
  passed, 0 failed (2026-11-28).

## Open

- [~] 9.9 The user tries the `/embo:init` hook-install offer on a real
  repo: hooks installed only on explicit choice; an existing hook is
  chained, not replaced. [verify: manual-run-user]
  → `embo-privacy install-hooks` on a real repo with `pre-commit`
    framework hooks kept them as `*.before-embo`, run first (2026-12-02).
    Left: the same through the `/embo:init` offer.
- [~] 13.7 Write embo's own policy file (shared git folder, never
  committed) declaring `tasks/` publishable (FR-14). Needs the owner's
  decision: the old local policy's term and path lists would have to
  move in without being read into a session transcript, and its path
  list is regular expressions the new prefix/exact format cannot hold.
  [verify: code-only]
  → Policy file written and hooks installed (owner-approved remote,
    author, never-publish paths and terms); a push of this branch scans
    clean (2026-12-02). Left: `tasks/` publishable and the old lists.
- [ ] 13.10 Let the visibility check work for remotes written as
  `alias:owner/repo`. A host alias exists to keep the real host out of
  the agent's context, so the real host is never looked up: no
  `ssh -G` (it would read the whole ssh config, including identity
  paths, and runs `Match exec` commands). Instead an optional policy
  key `github-hosts:` lists alias names that mean GitHub; a listed
  alias is treated as `github.com` for the slug and the visibility
  lookup. Output stays as now: remote name and visibility only, never
  the URL or a host name. Tests use fake alias names. [verify: auto-test]
- [~] 13.8 Run the full `/embo:init` and `/embo:start` flows with this
  branch's plugin and see the report and hook-state lines. The report
  line itself works live (2026-11-27); these flows need a scout reply in
  a later turn and user answers, so they do not fit a one-shot headless
  run. [verify: manual-run-claude]
- [X] 13.9 The home-path check must not flag a folder name that starts
  with a dot. `/home/[A-Za-z0-9._-]+` matches the fake home of a test
  (`$TMP/home/.local/state`), which refused a push of this branch on
  three test files; a real user name never starts with a dot. Test
  first in `privacy-policy-lib.test.sh`, then require the name's first
  character to be a letter, digit or `_` in all three patterns.
  [verify: auto-test]
  → 3 new cases failed before the fix, pass after: library 291, hook 72,
    embo-deliver 40, 0 failed. Live: `check-push --new HEAD` on this
    branch now reports only a report-only commit hash (2026-12-02).
- [~] 13.11 A push to an existing remote branch must skip commits that
  any remote-tracking ref already has, as a new branch does. Range mode
  listed `git rev-list A..B` alone, so after merging or rebasing the
  base branch into a feature branch the push re-scanned the base
  branch's public commits and was refused on other people's author
  addresses. Range mode now adds `--not --remotes`. [verify: auto-test]
  → New test failed before the fix, passes after: library 295, hook 72,
    embo-deliver 40, 0 failed (2026-12-03). Left: a real push of a
    feature branch with its base merged in, in the project that
    reported it, after `embo-privacy install-hooks` refreshes its copy.
- [ ] Leak follow-up (owner): the history scan found the owner's real
  home-folder path in already-pushed task docs, one occurrence still in
  the current tree. Removing it and asking GitHub Support to purge the
  old commits is the owner's decision. File, lines and commit hashes
  were given in the session only and must never be written into a
  committed file.
- [ ] 13.12 Privacy breaks by the agent itself: secret values shown or
  read, identity-revealing commands run, private details put into
  outside queries, ordinary files marked never-publish without
  checking. About 15 corrections in the 2026-12-08 review. No solution
  chosen; research first.
- [ ] 13.13 This repository's own installed hooks still hold the library
  copy from before 13.11 (`hook-state`: changed), so its pushes still
  re-scan already-published commits. `embo-privacy install-hooks` from
  the agent was refused by auto mode as touching oversight controls;
  the owner runs `/embo:init` or `! embo-privacy install-hooks`.
  [verify: manual-run-user]
- [ ] 13.14 The library suite's timing check fails only inside the
  dogfood worktree: commit check median about 1020 ms (limit 1 s)
  there against about 270 ms in the main tree, with byte-identical
  library and test files (2026-12-03). Cause not investigated.
  [verify: auto-test]
