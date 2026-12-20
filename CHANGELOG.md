# Changelog

All notable changes to the embo plugin are documented here.

## [Unreleased]

## [0.5.2] - 2026-12-20

### Changed

- When you ask a question, Claude answers it and stops, with no menu.
  When it offers a choice, everything you need is next to the question.

### Fixed

- Tool calls no longer get slower as a session grows long.
- In auto mode, ordinary commands no longer cause other actions sent
  with them to be refused.
- The privacy check stops with an error when one of its steps fails,
  instead of passing.

## [0.5.1] - 2026-12-17

### Fixed

- Sessions started with `/embo:start` are named after your project again,
  e.g. `my-app-3f`. Claude Code now generates a title from the first
  message, so they all looked alike. A name you chose stays.
- Commands that embo approves run when the project folder is
  write-protected.

## [0.5.0] - 2026-12-15

### Added

- Every "what next" menu ranks your open tasks and says why the first
  one comes first; `/embo:wrapup` records what you picked.
- `/embo:start headless` starts a session that no person is watching: it
  prints a short status and asks nothing.
- `/embo:wrapup` rewrites long task lists into their current state and
  ends the session with a clear banner.
- Commits and pushes are checked against a per-repository privacy policy
  when you have written one. With no policy, embo says so in one line
  and blocks nothing.
- The status line has a second row and shows the session stage: not
  started, started, wrap-up progress, wrapped up. Run `/embo:statusline`
  once to switch it on.

### Changed

- `/embo:start` reads only the opening of the README, and runs its
  start-up checks in one round under auto mode.

### Fixed

- The first `/embo:start` of a session no longer offers to wrap up.
- Commands with quoted text, paths outside the project or `git -C` are
  no longer refused by mistake.
- A command that begins with only a variable assignment no longer
  stalls the session.
- The status line shows `ctx —` until Claude Code reports a token count.
- `/embo:enable-corrections` works with current claude-mem.

## [0.4.0] - 2026-11-15

### Added

- embo refuses edits, commits and pushes while `main` or `master` is
  checked out; set `protected_branch_mode` in your profile to `warn` or `off`.
- embo warns, or refuses, when the checked-out branch does not match the
  task you are working on.
- embo keeps a local per-session log of what each session did (profile,
  duration, tool calls, commands); `embo-usage` summarizes it.
- A guide for using several GitHub accounts, one per directory.

### Fixed

- `/embo:worktree` opens a worktree on current Claude Code instead of
  reporting the worktree tools as missing, and names the real base branch.

## [0.3.1] - 2026-10-28

### Added

- `/embo:doctree <slug-or-description>` builds a feature's PRD, technical
  design and task list in one unattended run, each phase written by a
  fresh agent and reviewed by two that did not write it. It does not
  interview you: it works from a seed document in the task directory and
  records what it could not decide. Expect roughly 570k tokens and under
  an hour; use `/embo:prd` and friends when you want to answer questions
  yourself.

### Changed

- `/embo:worktree` now offers to apply `worktree.baseRef: "head"`, which
  bases a new worktree on your current branch instead of the remote
  default — without it, uncommitted and unpushed work is missing inside
  the new worktree. 0.3.0 only named the setting.

## [0.3.0] - 2026-10-20

### Added

- Work in parallel git worktrees: they share one index and memory, so
  no worktree needs re-indexing and deleting one loses nothing.
- `/embo:worktree` opens, lists, and cleans up worktrees, refusing to
  delete one that still holds uncommitted work.
- embo warns when you are editing one task's files on another task's
  branch, and names a branch that matches.

### Changed

- `/embo:wrapup` now asks less about obvious things: it records the
  session's work itself instead of asking you to approve each item.

### Fixed

- `/embo:init` indexes the code inside git submodules; repos using them
  were silently indexed without it.

## [0.2.11] - 2026-09-03

### Fixed

- A customized `~/.claude/statusline.sh` is no longer overwritten on
  session start: remove the `embo:auto-refresh` marker line from the
  file to opt out of automatic refresh. Stock copies keep the marker and
  keep updating.

## [0.2.10] - 2026-09-02

### Added

- Subagent rules: every spawned subagent starts with the session's
  working rules — decide routine things itself, check docs before
  stating facts, hand destructive actions (delete, force-push, merge)
  back instead of running them. Off: `SUBAGENT_RULES_DISABLED=1`.
- Shipped agents carry `permissionMode: acceptEdits` — manual installs
  edit files without prompts; plugin installs ignore the field.

### Fixed

- **`/embo:git deliver release` refuses an inconsistent release**:
  mismatched manifest versions, no CHANGELOG section for the version,
  or tag `vX.Y.Z` on another commit.

## [0.2.9] - 2026-09-01

### Added

- `/embo:wrapup` enforces session idempotency: at session end the docs
  tree (PRD / tech-design / tasks) must reflect everything decided,
  discovered, or completed — wrapup flags docs-first violations,
  unmarked task progress, decisions or findings with no doc home,
  unresolvable doc references, and corrections not yet workflow rules,
  and proposes each doc update for confirmation.
- FOLD-FIRST session rule (with enforcement checklist): a change to
  an existing feature amends the docs that cover it; a separate new
  doc is justified only when no amendment passes the replay test.
  The goal: replaying the docs tree from scratch rebuilds the same
  product.

### Changed

- Commands load leaner: `/embo:git` and `/embo:init` shed dead and
  duplicated blocks — the shipped prompt set is smaller than in
  0.2.8 despite the new features.

### Fixed

- `/embo:init` completes on repositories with arbitrarily large
  `tasks/` trees: it catalogues task docs by name instead of reading
  every file into the context window; task content is read later, per
  selected task, by the workflow commands.
- Session startup cost no longer grows with the task archive: the
  session-scout agent scans newest-first and stops when older files
  can no longer change the resumption recommendation.

## [0.2.8] - 2026-08-24

### Changed

- `/embo:start` runs faster and no longer stalls on permission
  dialogs.

### Added

- `embo-tokens` — measures the token cost of a prompt file.
- `embo-plugin-info` — reports the plugin's install state in one call.

## [0.2.7] - 2026-08-18

### Fixed

- **Live-Edit stays in one browser window.** Follow-up edits for the
  same task land in the same panel, not in a new browser that opens on
  the side.
- **Live-Edit never touches your backend without you asking.** Once
  the panel is up, files, database rows, CMS entries, and API payloads
  stay untouched until you say to save the change.
- Panel header shows the correct plugin version.
- **`/embo:git deliver release` on a reused feature branch works.**
  A follow-up release from a branch whose earlier PR was already
  merged now creates a new PR for the new commit, instead of
  silently skipping and tagging a stale commit.

## [0.2.6] - 2026-08-18

### Fixed

- **Live-Edit Mode is usable.** 0.2.5 shipped it broken. In
  `/embo:visual-impl` you now see the browser and the panel appears
  on the page.

## [0.2.5] - 2026-08-16

### Added

- `/embo:visual-impl` gains **Live-Edit Mode** — a WYSIWYG loop for
  tuning a page against a design or your own intent. You describe a
  change, or Claude proposes options; Claude applies it live on the
  page — no file edit, no rebuild. When the page looks right, you
  accept and Claude writes the changes back into the source at their
  real origins.
- **Profile access no longer prompts.** A new `embo-profile` command
  reads the active profile (or the shipped `default.yaml` fallback), so
  workflows can be pre-approved with one narrow `Bash(embo-profile *)`
  allow rule instead of whitelisting all of `~/.claude`. Requires `yq`.
- **Correction capture works out of the box.** When you steer how
  Claude works, Claude restates the correction as a one-line
  acknowledgment and a hook records it to a project-local
  `.claude/corrections.jsonl`. `/embo:improve` reads that file as its
  primary source. Running `/embo:enable-corrections` is still
  recommended — claude-mem's `correction` observations add semantic
  search across the history and cross-session context that the marker
  file alone doesn't carry; `/embo:improve` merges and deduplicates
  the two sources when both are present.
- **`/embo:health` checks for `yq`.** The profile system hard-requires
  it, so a `yq`-less environment now fails loudly at health-check time
  instead of on the first profile read.

### Fixed

- **`/embo:research:examine` and `/embo:research:verify` actually run
  their external check.** They pointed at the retired NotebookLM MCP
  name; the live server is `gemini-notebook-mcp`. Every run silently
  skipped the external prior-art pass and degraded to reasoning-only. A
  skipped external check now leads with a loud failure instead of being
  buried under a confident verdict.

## [0.2.4] - 2026-08-08

### Added

- **Behavioral rules stay in view at the point of action.** Each rule
  loaded at session start now carries a short checklist that the agent
  restates as a one-line artifact before the action the rule governs —
  the closing-choice decision, defending a position under questioning,
  keeping a command simple, and handing work to a subagent. The
  reminders are injected on every turn, so a rule is present when it is
  needed rather than only at the top of the session.
- **Delegation is a forced choice at a fixed point.** The agent commits
  to delegate-or-inline on its third file-opening call and states which,
  with a reason, instead of deciding by feel — so bulk exploration is
  handed to a subagent when that is the better move.
- **`/embo:start` costs less context.** Session start no longer repeats
  the recent-work memory that claude-mem already injects, and it reads
  task files through a scout agent instead of pulling every task file
  into the session in full. On `fast`/`minimal` profiles it stays
  briefer still, so starting a session leaves more room for the work.
- **`/embo:prd` asks about the wider goal** the change serves before
  writing, so the document reflects the surrounding context, not just
  the stated feature.
- **`/embo:research:verify` proves each acceptance criterion against a
  source** and returns a per-criterion proof table.

### Fixed

- **`/embo:start` no longer asks to approve reading your profile.** The
  command's profile-load step is pre-authorized, so starting a session
  does not prompt for the `active-profile.yaml` read each time.
- **`/embo:git`'s over-engineering check names what to cut.** The PR
  review step returns a concrete file-and-line cut list rather than
  general advice.
- **`/embo:research:examine` and `/embo:research:verify` report an
  external-source outage** instead of silently continuing with less
  checking when NotebookLM is unavailable, so a partial verification is
  visible as partial.

## [0.2.3] - 2026-07-22

### Added

- **Delegation prompts** — embo now pushes the agent to hand work to a
  subagent where that beats working in the main conversation: bulk
  exploration, an unbiased critique of something written this session,
  an independent proof of a risky approach, several independent tasks
  at once, or a noisy troubleshooting loop. Before bulk exploration the
  agent states a `Delegation:` line (its decision, before the reads),
  and at planning approval gates, during `/embo:impl` discovery, and in
  troubleshooting/delivery loops it offers a subagent through a choice
  prompt. Offers are never auto-run; declining one silences that kind
  for the session. Small targeted lookups and context-dependent work
  are left inline.
- **`/embo:git deliver` cuts a release in one approval** — the deliver
  flow gains a `release` mode: it delivers your change to the base
  branch, then tags `vX.Y.Z` and publishes a GitHub Release, all behind
  the single plan approval. The version manifests and CHANGELOG are
  edited by you beforehand and delivered like any other file; the tool
  writes no source files of its own.

### Fixed

- `/embo:git deliver` commits to the branch named in the plan, not
  whichever branch happens to be checked out. Delivering from `main`
  no longer lands the commit on `main` while pushing a different branch;
  the tool moves to the plan's branch first and refuses to commit
  directly onto a protected branch (`main`/`master`).

## [0.2.2] - 2026-07-20

### Fixed

- `/embo:visual-impl` (experimental) is usable end-to-end: it implements
  a Figma node as frontend code and verifies the built page against the
  design.
- `/embo:improve` reviews your saved corrections reliably in any shell,
  and does not resurface ones you have already reviewed.

## [0.2.1] - 2026-07-17

### Fixed

- Status line no longer reports `mem:DOWN` when claude-mem is running on
  a non-default port. The claude-mem worker port is per-user
  (`CLAUDE_MEM_WORKER_PORT` if set, else `37700 + uid % 100`), but
  `statusline.sh` had hardcoded `37777`. The env var is set in the
  worker's own process and is not reliably inherited by the status line,
  and installs pin it to different values, so the segment now probes
  candidate ports (env override, then the per-user formula, then the
  `37777` fallback) and uses the first that answers with valid JSON.

## [0.2.0] - 2026-07-17

### Added

- `/embo:visual-impl` (**experimental**) — a design-to-code loop that
  implements a Figma node and gates the build against the design with a
  numeric diff plus an independent `visual-qa-reviewer` agent (also
  new). Browser automation uses the **Playwright CLI** (token-efficient,
  scripted); Figma extraction stays on the Figma MCP. The target is any
  reachable URL (local dev server, hosted preview, staging, or sandbox),
  not only localhost. Labeled experimental — argument and output
  contract may change until promoted to stable.
- **Opt-in correction capture** — `/embo:enable-corrections` configures
  claude-mem to record a `correction` observation whenever you steer how
  Claude works, so `/embo:improve` has real data to learn from;
  `/embo:disable-corrections` fully reverses it. Machine-wide and
  reversible. A `RULE:RESTATE-CORRECTION` behavioral rule (injected every
  turn via `behavioral-reminder.sh`) makes Claude restate a correction
  before acting, so conversation-only corrections become captured
  observations instead of being lost.
- `/embo:improve` now finds saved corrections by reading claude-mem's
  relational store directly (the MCP `type=` filter is broken upstream,
  issue #3279 / fix PR #3289) and remembers reviewed items in a local
  curation file so they do not resurface.

## [0.1.5] - 2026-07-10

### Added

- Packaged embo as an installable Claude Code plugin (`plugin/`,
  `/embo:*` commands, marketplace manifest). Install via
  `/plugin marketplace add povesma/embo` + `/plugin install embo@embo`.
- Manual install path: `install.sh`/`uninstall.sh`, plus Windows
  PowerShell parity (`install.ps1`/`uninstall.ps1`).
- Status line: `plugin/bin/statusline-setup` + `/embo:statusline`.
- `/embo:git deliver` — one-approval rapid delivery: stage + commit +
  push + (open PR) + (merge) from a single plan-file approval, run by
  `plugin/bin/embo-deliver`. Now the default delivery path;
  `/embo:git commit`/`pr` remain for multi-commit or human-reviewed
  work.
- Token-efficient task file evidence format, a completeness gate for
  `/embo:start`, and a new `/embo:wrapup` session-end command.

### Fixed

- `embo-deliver` resolves `file:` paths against the repository root,
  regardless of the caller's working directory.
- An already-committed branch delivers cleanly (push + PR) with a
  loud warning, instead of an empty commit or a failure.
- The PR title is the commit message's first line; the full message
  goes to `--body` — keeps `pr`/`pr-merge` under GitHub's 256-character
  title cap for multi-line messages.
- A branch whose upstream doesn't match `origin/<branch>` (e.g. a
  worktree branch auto-tracking `origin/main`) pushes explicitly with
  `-u origin <branch>`.
- The `CLEAR-OPTIONS` closing-choice rule is injected verbatim on
  every prompt, so the choice-kind (exclusive/combinable/ordering)
  stays correct under a compliance challenge.

### Changed

- `/embo:git deliver`'s plan-file Write dialog is the single approval
  for the whole delivery cycle — no separate draft, no extra
  `AskUserQuestion`.
