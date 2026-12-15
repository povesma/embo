# 018-code-privacy-enforce Part B: Enforced commit and push privacy - Technical Design

**Status**: Draft
**PRD**: [2026-05-05-018-code-privacy-enforce-prd.md](2026-05-05-018-code-privacy-enforce-prd.md)
**Created**: 2026-11-26

## Overview

Part B adds a per-repository privacy policy, stored only in the
repository's shared git directory (never committed), and a checker that
runs at three independent layers so a private commit or an unvetted
push is refused whether it comes from the agent, from `embo-deliver`,
or from the user's own terminal:

1. **Real git hooks** (`pre-commit`, `pre-push`), installed by user
   choice, fail **closed** — the authoritative backstop.
2. **A Claude-Code `PreToolUse` hook** intercepts agent-issued
   `git`/`gh` Bash calls it can see; best-effort, fails **open** on its
   own internal errors (consistent with the existing hook convention),
   but **denies** on an actual finding.
3. **`embo-deliver`** calls the same checker functions directly before
   each of its internal `git push`/`gh` calls, since those run inside
   the script where layer 2 cannot see the command text.

All three layers call one shared library, so the policy logic is
written once.

## Current Architecture (RLM-verified)

Verified live on `feat/001-prd-claim-evidence` after merging `main`
(2026-11-26); the PRD's own file citations were stale on this branch
before that merge — see **Branch-currency note** below.

- `plugin/lib/git-command-lib.sh:233-267` `gcl_push_targets(subcommand,
  current_branch)` parses a `git push` command **line** (not live git
  state): discards the remote name (never resolves it to a URL),
  returns target branch names from refspecs, and returns **nothing**
  for `--tags`/`--all`/`--mirror` beyond a bare flag marker — a
  tags-only push today produces zero protected-branch targets. This
  confirms the PRD's claim that Part B must **extend**, not reuse, this
  function. Caller: `plugin/hooks/main-branch-guard.sh:250-264`.
- `plugin/hooks/hooks.json:64-72` registers `main-branch-guard.sh` on
  `PreToolUse` matcher `Edit|Write|NotebookEdit|Bash`. Its header
  (`main-branch-guard.sh:13-16`) states it **fails open on any
  uncertainty or internal error**; a trap (`:27-33`) converts any
  non-zero exit to exit 0. `approve-compound.sh:521` has the same
  fail-open convention (`trap 'exit 0' ERR`). Both hooks emit their
  refusal the same way: `{"hookSpecificOutput":{"hookEventName":
  "PreToolUse","permissionDecision":"deny","permissionDecisionReason":
  <reason>}}` on stdout, exit 0 (`approve-compound.sh:552,566,573`). No
  hook currently shares this JSON-emission code — each duplicates it.
- `plugin/bin/embo-deliver` publish call sites (current line numbers):
  `git commit` (`:318`), `git push -u origin BRANCH` (`:344`, plain
  `git push` at `:341`), `git push origin TAG` (`:470`), `gh pr create`
  (`:400`), `gh pr merge --squash` (`:411`), `gh release create`
  (`:487`). Every one of these runs inside the script, so layer 2 (the
  `PreToolUse` hook) only ever sees the `embo-deliver` invocation.
- `plugin/commands/init.md` and `plugin/commands/start.md`: no git-hook
  install or re-check logic exists today (confirmed by search for
  `core.hooksPath`, `pre-push`, `pre-commit`, `git-hook`) — FR-10's
  install offer and FR-10/story-5's re-check moments are net-new.
- No embo component calls `gh api` or `gh repo view`, and none reads
  `.gitignore`/the local exclude file — confirmed, matching the PRD's
  assumption.
- Full current hook roster (`plugin/hooks/hooks.json`): `SessionStart`
  (statusline-refresh, branch-task-check, session-identity,
  embo-telemetry-start), `UserPromptSubmit` (context-guard,
  behavioral-reminder, session-prompt-state), `SubagentStart`
  (subagent-rules), `PreToolUse` (approve-compound on `Bash`;
  main-branch-guard on `Edit|Write|NotebookEdit|Bash`; wrapup-guard on
  `AskUserQuestion`), `PostToolUse` (capture-correction, no matcher),
  `Stop` (capture-correction, embo-telemetry-write, closing-check),
  `SubagentStop` (embo-telemetry-subagent). No git-level hook
  (`core.hooksPath`/`pre-push`) is registered anywhere.
- Worktree-safe common-dir resolution already has precedent:
  `plugin/hooks/capture-correction.sh:70-75` resolves `.claude` to the
  main tree via `git rev-parse --path-format=absolute --git-common-dir`
  + parent; `plugin/commands/worktree.md:46-47` and
  `plugin/rlm_scripts/rlm_repl.py:91-105` use the same mechanism. Part
  B's policy/cache/marker storage reuses this exact pattern.

### Branch-currency note

The PRD's "Current State" citations (`git-command-lib.sh`,
`main-branch-guard.sh`) were verified **false on this branch** before
today: both files exist only on `main`/`release/0.4.0`, which this
branch had not yet merged (it forked 5 merges behind). The branch was
brought current by merging `main` (merge commit `179d965`) before this
design was written; the facts above are verified against that merged
state, not against memory or the PRD's original citations.

## Past Decisions (Claude-Mem)

- Task 055 (protected-branch guard): one `PreToolUse` hook plus a git
  command reader, fail-open by design so an internal bug never blocks
  unrelated work. Part B's layer 2 follows the same fail-open
  convention for its *own* errors, but still denies on a real finding
  — these are not the same thing.
- Task 027 FR-8 (shape guard, in `approve-compound.sh`): refusal with a
  rewrite hint, adopted after a prose rule failed under load. Part B's
  refusal messages follow the same "name the fix" style.
- Task 062 (worktree isolation): the shared-git-directory resolution
  pattern (`--git-common-dir`) is the established, tested way to make
  state worktree-safe; reused here rather than inventing a new one.

## Proposed Design

### Architecture

Four layers, one shared library:

```
git (real pre-commit / pre-push hooks)      -- authoritative, fails closed
        |
        v
plugin/lib/privacy-policy-lib.sh            -- shared checker functions
        ^                       ^
        |                       |
Claude-Code PreToolUse hook      embo-deliver
(privacy-guard.sh, best-effort,  (direct function calls before each
 fails open on its own errors,    publish call site)
 denies on a finding)
```

### Components

**New: `plugin/lib/privacy-policy-lib.sh`** (shared, sourced by all
three layers)
- `ppl_policy_path()` — `$(git rev-parse --path-format=absolute
  --git-common-dir)/embo/privacy-policy.conf`; a user-level default at
  `~/.config/embo/privacy-policy.conf` is **out of scope for v1** (the
  PRD calls it "optional"; every acceptance criterion is satisfiable
  with a repo-only policy, and a second layer of precedence rules is
  not needed until a user actually runs embo across many repos wanting
  one shared never-publish list — add it later as its own subtask if
  that need shows up).
- `ppl_read_policy()` — parses the fenced `privacy-policy` block
  (format reused from the one user project already running a working
  checker, per PRD evidence). A parse error, unknown key, or invalid
  path is reported with the offending line and does **not** block
  (FR-7); never-publish entries are prefix (trailing `/`) or exact path
  only — no globs.
- `ppl_check_commit(staged_files, author_email)` — FR-8: never-publish
  path match (prefix/exact) against staged additions/changes plus a
  per-entry `git ls-files` lookup for already-tracked files under each
  entry (not a whole-tree scan); content checks on **added lines
  only**: a pinned secret-format list, a private-terms list, 40-char
  commit-hash detection, home-directory paths; author email against
  the policy pattern. Output: file, check name, line number only —
  never the matched text (NFR-2). An author-email finding names the
  identity source, not a file. The exact regex list (secret formats,
  home-path patterns) is implementation detail with its own fixtures,
  not repeated here per the design's content rules — see **Files to
  Create**.
- `ppl_check_push(remote_name, range_refs, message_text)` — FR-9:
  resolves the remote's **push** URL itself from `remote_name`
  (`git remote get-url --push <remote>`, falling back to `get-url`
  when no push URL is set) — the live-git-call lives here, not in
  `gcl_push_targets`, which stays a pure command-line parser (see
  **Decisions taken** for why this split, not the reverse). Checks the
  resolved URL against the allowed-remotes list, never by name; calls
  `ppl_remote_state` for live visibility/fork status and **refuses
  regardless of the fork's own reported visibility when its `parent`
  is public** — a private-labelled fork of a public repo shares the
  public object pool, so "fork reports private" is not a safe signal
  (Review finding #6); fails closed when the host is unreachable
  unless the same resolved URL was verified within the cache window
  (see below); runs `ppl_check_commit`-equivalent content checks over
  every commit in `range_refs` (tags peeled to commits) **and over
  `message_text`** — commit messages, PR titles/bodies, and release
  notes are content too (Review finding #2), so callers at `/embo:git`
  and `/embo:wrapup`'s commit/PR/release steps pass that text in.
- `ppl_remote_state(push_url)` (FR-12) — the single read-only "live
  remote truth" function. Resolves `owner/repo` from the push URL and
  calls `gh repo view <owner>/<repo> --json isFork,visibility,parent`
  (**Decided** — see below). Caches the result keyed by resolved URL
  in `$(ppl_policy_path dir)/remote-cache.json` with a timestamp; the
  cache window is a fixed constant, **15 minutes**, chosen as short
  enough that a visibility change is caught the same working session
  but long enough to avoid a network round-trip on every push in a
  rapid `embo-deliver` loop — stored as its own named constant so a
  future session can tune it from one place. Every cache hit/miss is
  logged (the PRD requires the fallback to be logged, not silent).
- `ppl_emit_deny(reason)` (**Decided** — see below) — the one place
  that builds the `permissionDecision:"deny"` JSON, used by
  `privacy-guard.sh` only (the real git hooks communicate refusal the
  normal git way: non-zero exit plus a message on stderr, not JSON).
- `ppl_first_push_marker()` — a marker file in the shared git
  directory, written after the first push that passes the check;
  "first push of a repository" resets only if that marker is removed
  (manual, documented, never automatic — an automatic reset would let
  a bypass silently re-arm the detection).
- `ppl_once_marker(push_url, range_refs)` (Review finding #3) — a
  short-lived marker file (`<git-common-dir>/embo/once/<hash of
  push_url+range_refs>`, a few seconds' TTL) written by whichever
  layer runs `ppl_check_push` first for a given push. The embo-deliver
  call site and the installed `pre-push` hook both check it before
  running the full check: if a fresh marker already records a pass for
  the exact same `(push_url, range_refs)`, the second layer skips
  straight to "pass" instead of re-running `gh repo view` and the
  content scan a second time. This is the deny-wins exception: a
  **deny** is never skipped or cached — only a prior **pass** short-
  circuits the next layer, so two layers can never disagree on a
  refusal.
- `ppl_report_repo_start()` (FR-11, PRD Story 1) — reads the policy
  (or reports its absence in one line, never blocking) and calls
  `ppl_remote_state` for the configured remote's live visibility/fork
  status. Called from `/embo:init` (first run in a repository) and
  from the first agent-issued `git commit` each session (detected via
  the existing `ppl_first_push_marker`-style session check) per Story
  1 AC1's "the first agent commit" half. A fork of a public repository
  is flagged in the one-line report as "cannot become private."
- `ppl_scan_history(range)` (FR-13, PRD Story 6) — a manual,
  explicitly-invoked mode, **never run from a hook**: walks
  already-pushed commits in `range` (default: full history) for
  never-publish/private-terms/secret-format matches, reusing the same
  pattern lists as `ppl_check_commit` but against historical content
  rather than a staged diff. On a match, stops short of printing the
  matched text, reports full 40-character commit hashes **to the
  session only** (never written to a committed file), and does not
  attempt any fix by further pushes — it names the host's support
  channel for purging, per Story 6 AC2. Invoked as a new
  `/embo:privacy-scan` command (or a flag on an existing command —
  left to `/embo:tasks` to decide the exact surface) so it is never
  accidentally run per commit.
- `ppl_allowlist_check(file, check, line_fingerprint)` (Review finding
  #12) — before a finding is reported, checked against
  `<git-common-dir>/embo/allowlist.conf`: an entry is exact (file path
  + check name + a content fingerprint of the matched line, not the
  line number alone, so the entry survives unrelated edits above it),
  carries a required reason and the date it was added, and is logged
  every time it suppresses a finding. Capped at 50 entries — past the
  cap, the oldest unused entry is reported as a candidate for removal
  rather than silently growing forever. This is distinct from the
  pattern-design false-positive avoidance in NFR-3 (placeholder
  templates, public selectors): those never match in the first place;
  the allow-list is for a genuine match a human has reviewed and
  accepted.
- `ppl_check_gitignore()` (Review finding #13, PRD Story 2 AC3) — reads
  `.gitignore` at the same point the policy is read; an ignore entry
  that matches a never-publish entry or a private term is reported
  (the committed ignore file would itself disclose the private
  structure by naming it), and embo moves that entry into the
  repository's local exclude file (`<git-dir>/info/exclude`, never
  committed) instead, adding a matching never-publish entry so the
  content stays covered after the move (Review finding #13's second
  half).

**New: `plugin/githooks/pre-commit` / `plugin/githooks/pre-push`**
(installed templates)
- Each is a thin script: if an existing hook is already present at the
  target path, run it first and stop on its failure (chaining, never
  replacing — PRD constraint); then source the library and call
  `ppl_check_commit` / `ppl_check_push`.
- **Install layout (decided 2026-11-27).** The plugin's own folder is
  not reachable from a user's terminal and changes with each version,
  so `ppl_install_hooks` copies the two hooks *and* the library into
  the hooks folder (`embo-privacy-policy-lib.sh`); the hooks source
  that copy. An existing hook is renamed `<hook>.before-embo` and run
  first. The installer writes only when the hooks folder (from `git
  rev-parse --git-path hooks`) lies inside the repository's common git
  folder: a `core.hooksPath` inside the working tree would get the
  hooks committed, and one pointing at a shared folder would affect
  every repository, so both are reported and left alone.
  `ppl_hook_state` compares the installed copies with the shipped ones. **Fails closed**: a genuine policy violation exits
  non-zero; an internal error in the library also exits non-zero
  (these are the authoritative layer — Review finding #1 is explicit
  that this must not share the fail-open convention of
  `main-branch-guard.sh`). `pre-push` reads git's standard stdin
  ref-update lines (`<local ref> <local sha1> <remote ref> <remote
  sha1>`) and `$1`/`$2` (remote name/URL) — the real commit range and
  remote identity, not a command-line guess (FR-9's "taking the remote
  identity and the range from what git hands the pre-push hook").
  Tags are peeled to commits before the content check; an all-zero
  local sha1 (a delete) skips the content scan but still checks the
  remote. Symmetrically, when the **remote** sha1 is all-zero (a new
  ref — e.g. the first push of a branch), the range is every commit
  reachable from the local sha1 and **not** reachable from any
  existing remote-tracking ref — never a merge-base-against-zero
  (which would be the full branch history) and never an unscoped scan
  (Review finding #5, both halves).

**New: `plugin/hooks/privacy-guard.sh`** (Claude-Code `PreToolUse`
hook, registered on matcher `Bash`)
- Recognizes `git commit`, `git push`, and publishing `gh` commands
  (`gh pr create`, `gh pr merge`, `gh release create`, `gh repo create
  --push`) via the extended `gcl_push_targets` (below). Best-effort
  parse of the command **text** (it cannot see staged diffs or real
  ref-update lines — only the git hooks can); calls the same
  `ppl_check_*` functions with what it can parse.
  Also refuses, regardless of parse success: `--no-verify` / `-n` on
  any git command, a `core.hooksPath` change, `git remote add` /
  `git remote set-url` for a remote the checker has not approved
  (FR-10/story 5's "Claude Code layer refuses agent commands that
  switch the check off or move around it"), and — Review finding #7's
  "agent host-API write tools are refused" half — any non-`GET` `gh
  api` call and any `curl`/similar call targeting a known host API
  endpoint (these can publish content without ever running a
  recognized `git`/`gh` publish command, defeating this layer
  entirely).
  Fails **open** on its own internal error (matches the existing
  `PreToolUse` convention; the real git hooks are the backstop that
  fails closed) — denies only on an actual finding. Applies tool-wide,
  including to subagent-issued Bash calls, the same as the existing
  `main-branch-guard.sh` (also matcher `Bash`) already does (Review
  finding #14) — a subagent `git push` fixture is part of the Testing
  Strategy below.

**Modified: `plugin/lib/git-command-lib.sh` `gcl_push_targets`**
(`:233-267`) — extend to also return, per invocation: the remote name
(currently discarded, now captured) and explicit `--tags`/`--all`/
`--delete` flags as structured fields rather than only a branch-name
list. It stays a **pure command-line parser** — no live git calls — so
URL resolution is deliberately not added here; `ppl_check_push` resolves
the push URL itself from the remote name this function now returns
(see **Decisions taken**). As built (2026-11-27): the full parse moved
into a new `gcl_push_info`, which prints `remote <name>`, `flag
all|mirror|tags|delete` and `ref <source>:<destination>` lines (`:` is
safe because ref names cannot contain it); `gcl_push_targets` is now a
thin layer over it with byte-identical output, so
`main-branch-guard.sh` needed no change and its suite still passes.

**Modified: `plugin/bin/embo-deliver`** — before `:318` (commit),
`:341/:344` (branch push), `:470` (tag push), `:400` (PR create),
`:411` (PR merge), `:487` (release create): call
`ppl_check_commit`/`ppl_check_push` with the already-known parameters
(files, remote, branch/tag) and abort the step on a deny, printing the
same reason text layer 1/2 would show.

**Modified: `plugin/commands/init.md`** — add a step offering to
install the git hooks (showing exactly what gets added), resolving the
real hooks folder via `git rev-parse --git-path hooks` (worktree-safe,
honors a configured `core.hooksPath`), chaining any existing hook.
Nothing is installed without the user's explicit choice (story 5).

**Modified: `plugin/commands/start.md`** — add a hook-state check
(hooks present and the installed file matches the shipped template's
hash) to the existing session-start reporting; "hooks inactive" is
reported loudly, not silently skipped.

### Decisions taken

(Both technical choices below were offered to the user with a
recommended default; the user deferred both — "you decide" — so the
recommended default is adopted, stated here for the record.)

1. **Shared refusal-JSON helper, not a 4th duplicate.** `ppl_emit_deny`
   is added once; the 3 existing hooks (`approve-compound.sh`,
   `main-branch-guard.sh`, `wrapup-guard.sh`) are left untouched — this
   only stops the *new* hook from being a 4th copy of the same ~10
   lines, it does not force a rewrite of working code.
2. **`gh repo view --json isFork,visibility,parent` for live remote
   state.** `gh` is already a hard dependency (used throughout
   `embo-deliver`), so this needs no new auth path. Correction
   (2026-11-27): the `gh` documentation does not show the `parent`
   field carrying the parent's visibility (its usual shape is id, name
   and owner), so when `isFork` is true a second call,
   `gh repo view <parent-owner>/<parent-name> --json visibility`,
   reads it. That works whichever shape `parent` has. Every `gh` call
   runs under a time limit. Non-GitHub-host
   support is out of scope (the PRD's evidence is GitHub-only; adding
   GitLab/Bitbucket would need its own research pass and is not asked
   for).
3. **`gcl_push_targets` stays a pure parser; URL resolution moves to
   `ppl_check_push`.** The function is documented (and tested) today
   as parsing only the command line, with no live git calls — adding a
   `git remote get-url --push` call inside it would silently change
   that contract for its existing caller (`main-branch-guard.sh`,
   which has no need for a URL). Resolving the URL in `ppl_check_push`
   instead, from the remote name `gcl_push_targets` already returns,
   keeps the shared function's existing behavior and tests untouched.

### Data Models

**Policy file** (`<git-common-dir>/embo/privacy-policy.conf`, never
committed). Only the lines inside a fenced `privacy-policy` block are
read; text outside the fence is free-form notes:
````
```privacy-policy
visibility: private
allowed-remotes:
  - <resolved-push-url-or-prefix>
author-email: <extended regex, matched against the whole address>
commit-hashes: report
never-publish:
  - <path-prefix>/
  - <exact/path>
private-terms:
  - <extended regex, case-insensitive>
```
````

- `visibility` (`public` | `private`) is the declared visibility; a
  push is refused when the host's live visibility differs (PRD Story 4).
- `commit-hashes` (`report` | `block`, default `report`): full commit
  hashes in added lines are reported, and block only when set to
  `block` (PRD Story 3).
- `private-terms` are extended regexes, matching the working practice
  of the one existing local policy in this repository.
- Validation (FR-7): an unknown key, a bad value, a list item outside
  a list key, a missing closing fence, or a never-publish entry that is
  absolute, contains `..`, contains a glob character, or is empty is
  reported as `line N: <problem>` and that entry is dropped; parsing
  continues and nothing blocks. Messages never echo the entry text —
  the policy is private, and the session transcript is not.
- Bash 3.2 has no associative arrays, so `ppl_read_policy` loads the
  policy into plain globals (`PPL_VISIBILITY`, `PPL_AUTHOR_EMAIL`,
  `PPL_COMMIT_HASHES`) and indexed arrays (`PPL_ALLOWED_REMOTES`,
  `PPL_NEVER_PUBLISH`, `PPL_PRIVATE_TERMS`). It returns 1 with a
  one-line notice when no policy exists.

**Remote-state cache** (`<git-common-dir>/embo/remote-cache.json`):
one JSON object keyed by resolved push URL, each entry `{visibility,
isFork, parentVisibility, checkedAt}`.

**First-push marker** (`<git-common-dir>/embo/first-push-ok`): empty
marker file; its mere presence means "not the first push anymore."

**Allow-list** (`<git-common-dir>/embo/allowlist.conf`): one entry per
line, tab-separated `file`, `check`, `lineFingerprint` (SHA-256 of the
matched line), `addedOn` (YYYY-MM-DD), `reason`; `#` lines are
comments. An entry missing a field is reported by line number and
skipped. Capped at 50.

**Once-per-push markers** (`<git-common-dir>/embo/once/<hash>`):
short-lived (seconds-scale TTL) files recording a **pass** only — a
deny is never cached (Review finding #3).

### API Design

No new network-facing API. The only external call is `gh repo view`
(read-only, already-authenticated CLI).

### Integration Points

- `plugin/lib/git-command-lib.sh` (extended, shared with
  `main-branch-guard.sh`).
- `plugin/hooks/hooks.json` (new `PreToolUse` entry for
  `privacy-guard.sh`, matcher `Bash`).
- `plugin/bin/embo-deliver` (direct calls at the 6 publish sites
  above).
- `plugin/commands/init.md` (hook install offer, `ppl_report_repo_start`
  on first run).
- `plugin/commands/start.md` (hook-state re-check).
- `plugin/commands/git.md` — its commit (`:239`), push (`:245`), and
  `gh pr create` (`:351`) steps are agent-issued Bash calls, covered by
  layer 2's generic command recognition like any other agent `git`/`gh`
  call; its commit message / PR title+body text is passed to
  `ppl_check_push`'s content check (Review finding #2).
- `plugin/commands/wrapup.md` — its commit handoff is covered the same
  way; a `/embo:git deliver` `release` mode's release notes are
  likewise checked as content, via `embo-deliver`'s direct call at the
  `gh release create` site.
- `gh` CLI (read-only `repo view`; `privacy-guard.sh` also recognizes
  and refuses non-`GET` `gh api` calls, see Components).

### Error Handling

- Git-level hooks (`pre-commit`, `pre-push`): fail closed on both a
  finding and an internal error (authoritative layer).
- `privacy-guard.sh` (Claude-Code layer): fails open on its own
  internal error, denies on a finding (best-effort layer, matching
  house convention).
- `embo-deliver`: a deny from `ppl_check_*` aborts the current step
  with the same reason text; an internal library error is **not**
  swallowed — `embo-deliver` already propagates non-zero exits from
  its `run` wrapper, so a library bug surfaces as a visible failure
  rather than a silent pass.
- A missing or unparseable policy never blocks (FR-7) — this applies
  to all three layers identically.

### Testing Strategy

Sibling `*.test.sh` fixture tests, matching the existing convention
(`git-command-lib.test.sh`, `main-branch-guard.test.sh`). Fixtures
required by the PRD: a placeholder-only template and public-selector
fixture (zero findings), a never-publish path hit, a secret-format
hit, a home-path hit, an author-email mismatch, a full-hash-in-added-
lines hit, a tags-only push (must still produce a target now that
`gcl_push_targets` is extended), a worktree-originated push, a
host-stubbed visibility mismatch, a host-unreachable-but-cached case,
a host-unreachable-and-uncached case (refused), a stubbed
`isFork:true, visibility:private, parent.visibility:public` push
(refused — Review finding #6), a new-ref first-branch-push range test
(scoped to unreachable-from-remote-tracking commits only, not full
history — Review finding #5), a subagent-issued `git push` refused by
`privacy-guard.sh` the same as a main-agent one (Review finding #14),
an allow-listed finding suppressed-and-logged versus an unlisted
identical finding still reported (Review finding #12), a `.gitignore`
entry matching a never-publish term moved to the local exclude file
with a mirrored never-publish entry added (Review finding #13), and a
commit-message/PR-body/release-notes content hit (Review finding #2).
A linked worktree's own directory is excluded from
`ppl_check_commit`'s scans implicitly — `git ls-files` never lists it,
since `.worktrees/`/`.claude/worktrees/` are already gitignored
(Review finding #10) — a fixture confirms this rather than adding new
exclusion logic.

### Verification Approach

| Requirement | Method | Scope | Expected Evidence |
|-------------|--------|-------|-------------------|
| FR-7: local-only policy, never blocks on missing/invalid | `auto-test` | unit | fixture: missing policy → one-line report, exit 0; parse error → line number reported, exit 0 |
| FR-8: commit check | `auto-test` | unit | fixture set: each category (never-publish, secret format, private term, hash, home path, author email) produces exactly the expected file/line output, no matched text printed |
| FR-9: push check | `auto-test` + `manual-run-claude` | unit + integration | fixture: disallowed remote refused by resolved URL; stubbed host mismatch refused; live run: a real push through the pre-push hook |
| FR-10: every push path, activation, re-check | `manual-run-claude` | integration | one live check per path: git hook, `privacy-guard.sh`-intercepted agent push, `embo-deliver` push — each refuses a disallowed-remote fixture |
| FR-11: repo-start detection | `manual-run-claude` | integration | `/embo:init` on a fresh repo reports no-policy / fork / public in one line |
| FR-12: live remote truth | `auto-test` | unit | stubbed `gh repo view` response drives the report; a stale local ref is proven NOT to change the answer |
| FR-13: leak response | `manual-run-claude` | integration | history-scan mode run against a fixture with a planted never-publish commit; full hashes shown in session only |
| FR-14: task docs committed by default | `code-only` | — | embo's own policy file declares `tasks/` publishable; documented |
| NFR-1: performance | `auto-test` | unit | benchmark test on a fixture repo of several thousand files, median and max asserted |
| NFR-2: security | `auto-test` | unit | fixture asserts no output line contains the matched text; no network call is made during a commit-only test |
| NFR-3: usability | `manual-run-claude` | integration | one push with multiple findings produces exactly one confirmation, not one per finding |
| NFR-4: portability | `auto-test` | unit | fixtures run under `bash`+`jq` only; a worktree fixture passes |

## Trade-offs

- **Fail-closed git hooks vs. a single fail-open layer.** Considered
  making every layer fail open (simpler, matches existing hook
  convention everywhere) — rejected: Review finding #1 and the PRD's
  Wider Context are explicit that a push cannot be undone, so the
  layer that is actually authoritative must not silently let a bug
  through. The chosen split (closed at the git level, open at the
  best-effort Claude-Code level) keeps the convention where it already
  works (agent layer) and strengthens it only where irreversibility
  demands it (git level). **Recommended and adopted.**
- **Shared helper vs. duplicate JSON emission** — see Decisions taken.
- **Repo-only policy vs. repo + user-level default** — see Components,
  `ppl_policy_path`. Deferred past v1; recoverable to add later since
  no stored format changes, only a new merge step in `ppl_read_policy`.
- **Hardcoded cache-window constant vs. an externally-overridable file
  with a logged override** (Review finding #9 asks for the latter).
  This design adopts the simpler hardcoded constant deliberately: no
  user has asked to tune the 15-minute window yet, and a constant in
  one named place in the library is still a one-line change away from
  being overridable later. This is a **visible deviation** from the
  review finding's literal wording, not a silent drop — if tuning
  becomes a real need, add `<git-common-dir>/embo/cache-window.conf`
  read by `ppl_remote_state` with a logged line on every non-default
  read, without touching the cache's own data model.

## Implementation Constraints

- Must integrate with: `git-command-lib.sh`'s push recognition,
  `approve-compound.sh`'s refusal pattern (same JSON shape, not the
  same code), `embo-deliver`, `/embo:init`, `/embo:start`.
- Must follow: refusal with a rewrite hint; sibling `*.test.sh`
  fixtures; fail loudly, never silently allow (except the one
  deliberate exception: a missing/invalid policy never blocks, FR-7).
- Cannot change: the user's existing git hooks — chain, never replace.
- Bash + `jq` only (NFR-4); no new language runtime.

## Files to Create/Modify

**Create**:
- `plugin/lib/privacy-policy-lib.sh` — shared checker functions.
- `plugin/lib/privacy-policy-lib.test.sh` — fixtures listed above.
- `plugin/githooks/pre-commit`, `plugin/githooks/pre-push` — installed
  git-hook templates.
- `plugin/hooks/privacy-guard.sh` — Claude-Code `PreToolUse` hook.
- `plugin/hooks/privacy-guard.test.sh`.

**Modify**:
- `plugin/lib/git-command-lib.sh:229-265` — extend `gcl_push_targets`
  with remote identity, resolved push URL, and tag/all/delete flags.
- `plugin/hooks/main-branch-guard.sh:250-264` — read the extended
  output shape.
- `plugin/hooks/hooks.json` — register `privacy-guard.sh` on
  `PreToolUse`/`Bash`.
- `plugin/bin/embo-deliver` — add checker calls at the 6 publish sites.
- `plugin/commands/init.md` — hook-install offer.
- `plugin/commands/start.md` — hook-state re-check.
- `README.md` — document the policy file format and the "unchecked
  from your own terminal without hooks" caveat (story 5).

## Dependencies

**External**: `gh` CLI (already required), `jq` (already required).
**Internal**: `git-command-lib.sh` (extended), the shared
`--git-common-dir` resolution pattern used by `capture-correction.sh`.

## Security Considerations

- No output path ever prints the matched text (NFR-2) — only file,
  check name, line number, or (for author email) the identity source.
- The policy file itself is never committed and carries no
  publicly-disclosing fields, per the PRD's own "Policy-file
  disclosure" analysis — nothing to re-litigate here.
- The cache and marker files live in the shared git directory, which
  git never tracks and a `.gitignore` entry cannot accidentally expose.

## Performance Considerations

- Commit check: staged diff only, per-entry `git ls-files` (not a
  whole-tree scan), no network call — targets NFR-1's median under 1s.
- Push check: one `gh repo view` call per resolved push URL, cached 15
  minutes, so a loop of several pushes to the same remote costs at
  most one network round-trip.

## Rollback Plan

- The git hooks are templates installed by explicit user choice; `rm`
  the installed `pre-commit`/`pre-push` files (or the single line that
  chains to them, if an existing hook was present) reverts to no
  enforcement at that layer.
- The Claude-Code layer is reverted by removing its `hooks.json` entry.
- `embo-deliver`'s calls are reverted by removing the 6 call sites.
- No data migration: the policy/cache/marker files are additive and
  inert if the code that reads them is removed.

## References

### Code (RLM)
- `plugin/lib/git-command-lib.sh:229-265` — the push-target parser
  Part B extends.
- `plugin/hooks/main-branch-guard.sh:13-33` — the fail-open convention
  Part B's git-level layer deliberately does not copy.
- `plugin/hooks/approve-compound.sh:552-573` — the refusal JSON shape
  reused (not the code itself).
- `plugin/hooks/capture-correction.sh:70-75` — the worktree-safe
  common-dir resolution pattern reused for policy/cache storage.

### History (claude-mem)
- Task 055 protected-branch guard; task 027 FR-8 shape guard; task 062
  worktree isolation's shared-state resolution pattern.

---

**Next Steps**:
1. Review and refine this design
2. Run `/embo:tasks` for task breakdown
