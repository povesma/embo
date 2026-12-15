# 071: /embo:start UX fixes and token efficiency — Task List

PRD and tech-design in this folder. Planned as 068; renumbered because
068 was taken on `main`.

## Facts to keep

- **CHECKLIST blocks are never shortened**: the hook re-injects them
  verbatim. Each must start with a `[<NAME> checklist]` line, which the
  extractor anchors on.
- Token counts use `embo-tokens`, the chars/4 column.
- Judge a headless run (`claude -p ... --permission-prompts none`) by
  each call's error result: the `permission_denials` field stays empty
  for these denials.
- Headless mode is stored by `embo-session-state mode`;
  `session-prompt-state.sh` writes it when the prompt starts with
  `/embo:start headless`, before the model runs, so the same turn's Stop
  hook sees it. `EMBO_HEADLESS=1` is a second source. In headless mode
  `closing-check.sh` refuses nothing and `behavioral-reminder.sh` adds
  the HEADLESS checklist; subagents never get it.
- A headless caller needs exactly: `Bash(embo-session-state *)`,
  `Bash(embo-task-state open *)`, `Bash(embo-profile show)`,
  `Bash(rlm_repl status)`, `Bash(git log --oneline -10)`,
  `Bash(git diff --stat HEAD)`, `Bash(embo-privacy report)`.
- When the agent itself calls `/embo:start` a second time, the host
  replies "already loaded" and runs nothing; a fast-path check needs the
  user to type it.

## Decisions

- **Double menu.** Subagents start in the background by default and
  their result arrives in a later turn, so the scout cannot be made to
  block (`background: false` has no effect; no documented per-call
  option). Fix: `start.md` emits nothing until the scout's notification
  arrives, then one summary and one menu.
- **Fast path** keys on the per-session state file
  (`embo-session-state phase`), not on a marker in the conversation.
- **`session-scout.md` is not tightened**: the summary depends on its
  digest, and the saving would be about 130 tokens.

## Done (2026-10-29 to 11-24)

- [X] 1.0 One summary and one menu per `/embo:start`, drawn from the
  scout's digest. → live run
- [X] 2.1 `start.md` rules tightened, every governing sentence and
  CHECKLIST block kept. → 8,866 → 6,689 tokens (target ≤ 6,700), after
  also absorbing the DECIDE-OR-ASK widening from task 025; 13 RULE and
  6 CHECKLIST blocks; `behavioral-reminder.test.sh` 30/30
- [X] 2.2 Fast path for a repeat run in the same session: only the two
  git commands, a delta note, then the menu.
- [X] 3.0 Shorter command files, no behaviour lost. → prd 4,113 → 3,165;
  tech-design 2,800 → 2,254; tasks 2,612 → 2,142; impl 4,470 → 3,925
  (below the 15% target on purpose: the rest is evidence gates and
  verify types)
- [X] 4.0 Shorter agent files. → examine-advisor 1,283 → 950;
  approach-validator 2,711 → 2,257
- [X] 5.0 No approval prompt when `/embo:start` runs headless. → 11
  tool calls, none denied, phase written as `started`; needed
  `Bash(embo-session-state *)` in `start.md`'s `allowed-tools`. Not
  done: comparison with the state before Stories 1-2.
- [X] 2.3 Fast path checked live: a second user-typed `/embo:start` in
  one session ran only the two git commands, a delta note and the menu.
- [X] 10.0 `/embo:start headless` for helper sessions with no human: no
  dialog, README, memory search or scout; at most 8 status lines, the
  `embo-task-state open` listing, last line `embo:start done`. → suites
  green; a dontAsk run of the dogfood copy succeeded with no denials and
  nothing refused. Not yet seen: a helper started by boss-of-web.

## Open

- [ ] 3.1 After merging `main` (doc-tree unattended mode), `tasks.md` is
  2,473 tokens (target ≤ 2,220) and `tech-design.md` 2,513 (≤ 2,380);
  `prd.md` 3,387 and `start.md` 6,696 still meet theirs. Tighten again or
  accept the new feature text as the cost. [verify: code-only]

- [ ] 6.0 PROPOSAL, not approved: `omitClaudeMd: true` (Claude Code
  2.1.271+) is set on `session-scout` and `rlm-subcall` on this branch
  (commit `1011f67`). For: each spawn loads the user and project
  CLAUDE.md (~8k tokens here); the scout used 46k tokens for one digest.
  Against: the agent then ignores the user's CLAUDE.md rules, unseen.
  Owner's direction: judge each agent on its own, not as a blanket rule.
  - [ ] 6.1 Per agent, list its tools and inputs and which of the user's
    CLAUDE.md rules could apply; recommend keep or drop. [verify: code-only]
  - [ ] 6.2 Measure a scout run's tokens with and without the field.
    [verify: manual-run-claude]
  - [ ] 6.3 Owner decides per agent; remove the field where not approved.
    [verify: manual-run-user]

- [ ] 7.0 `/embo:start` in a subfolder of a repo (found by the rule
  bench, task 047, 2026-11-26): (a) the session-phase step asks for a
  home-relative `~/…` root path, which embo's own shape guard refuses;
  (b) the scout cannot read `tasks/` from a subfolder, so the summary
  has no active tasks. [verify: manual-run-claude]

- [ ] 8.0 Startup load embo controls, measured 2026-11-25 with
  `embo-tokens`: no embo command sets `disable-model-invocation`, so
  every command description loads on every request; the per-prompt
  checklists add ~1.4k tokens per prompt and stay in context. Proposed
  by the user: an embo skill that trims a project's CLAUDE.md (it loads
  into every session and subagent). Not decided which of these to
  build. [verify: manual-run-claude]
  - [~] 8.1 `/embo:start` reads only the first 40 lines of the README
    (`limit: 40`), enough for the one-line overview: 6,573 → ~500
    tokens in this repo. → `wiring.test.sh` 18/18 (red first). Left: a
    fresh `/embo:start` shows a correct overview line.
    [verify: manual-run-claude]

- [ ] 9.0 The `/embo:start` menu offers "Wrap up" on a first start,
  when the session has done no work (raised by the user, 2026-12-09).
  Required: offer it only after work is done (a repeat start, or
  commits or uncommitted changes in the session), with "context N%
  used" in its description, because the status line is hidden while a
  question dialog is open. Rejected: printing the percentage from a
  hook on every prompt. Preferred: an `embo-session-state context <id>`
  subcommand reading the percentage `statusline.sh` already saves to
  the per-session `.cc.json` file, called once when the menu is built;
  works only where the embo status line is installed.
  [verify: auto-test + manual-run-user]
  - [X] 9.1 First-start menu drops "wrap up": start.md and the
    closing-check block message no longer list it; the repeat-start
    menu may offer it. Raised a second time on 2026-12-10: the cause
    was the command text and the hook message prescribing it, not the
    model. Wiring 17/0 (3 cases red first), closing-check 64/0. Live: a
    first `/embo:start` in another repository closed with no wrap-up
    option (user-confirmed).
  - [ ] 9.2 Context-percentage description on the wrap-up option
    (the `embo-session-state context <id>` design above). Not started.

- [ ] 10.1 Headless start under the Claude Code Bash sandbox (reported
  by boss-of-web, 2026-12-10, first real helper through herdr). The
  flow itself worked: no dialog, `embo:start done`, nothing refused by
  the closing check. But boss runs helpers with the sandbox on
  (`sandbox.enabled`, `failIfUnavailable`, no unsandboxed commands,
  `filesystem.denyWrite` = the working folder, `allowWrite` = its own
  data folder and `~/.local/state/embo`), and every embo program failed
  with exit 126 "Operation not permitted" when run from the plugin
  folder (a worktree under `.claude/worktrees/` in the home folder),
  including `git log`/`git diff`, because the capture hook wraps them
  in `embo-capture.sh` from the same folder. Questions to answer by
  test, not reasoning: (1) why the sandbox refuses to execute from that
  folder and which sandbox setting permits it; (2) whether the capture
  hook must leave commands unwrapped in a headless session (capture
  files under the project's `tmp/` cannot be written there); (3) every
  folder the headless flow writes to (expected: only the session-state
  folder). Boss waits for these before building its helper start.
  [verify: manual-run-claude — `claude -p` with boss's sandbox
  settings]

- [ ] 11.0 The scout's "Recommended next" does not follow its stated
  rule, "resume what the user touched last" (seen 2026-12-10):
  (a) it has only Read/Grep/Glob, none of which returns a modification
  time, so it ranks by the filename date — the task's creation date;
  (b) it reads `tasks/` in the launch checkout, not the worktree where
  the task's branch lives, and recommended an item already done there;
  (c) which subtask it names is its own judgment (it skipped items
  needing a live run), a rule written nowhere. Candidate fixes, not
  decided: pass it the real last-changed order (from git), point it at
  the task's worktree, write the subtask rule into `session-scout.md`.
  [verify: auto-test + manual-run-claude]

- [~] 12.0 In auto mode, `/embo:start`'s parallel batch keeps the
  privacy line and the task ranking. Cause of the refusals ("no verdict
  ... another call in this response was changed"): `approve-compound.sh`
  rewrites every command that matches a settings allow rule, and a
  rewritten sibling voids the review of a command that has none; the
  hook does not read a command's `allowed-tools`. Fix, chosen by the
  user: the hook approves exactly `embo-privacy report` and
  `embo-next rank [--session <id>] [tasks]`; deny rules win; a redirect,
  env prefix or compound is not covered. → `approve-compound.test.sh`
  247/247; both ran live beside rewritten calls. Left: a fresh
  `/embo:start` in auto mode with no refused call. Other mixed batches
  still fail. [verify: manual-run-claude]

- [ ] 2.3 Live check of the fast path. Needs the user to type
  `/embo:start` twice in one session: when the agent itself calls the
  command a second time, the host replies "already loaded" and runs
  nothing. [verify: manual-run-claude]
