# Session State and Statusline Indicator - Task List

A per-session state file records where a session is (new, started,
wrapping up, wrapped up); the statusline shows it without calling git.
Code: `plugin/bin/embo-session-state` (writer, + `.test.sh`),
`plugin/hooks/session-identity.sh` (SessionStart baseline),
`plugin/hooks/session-prompt-state.sh` (UserPromptSubmit resume),
`plugin/statusline.sh` (`embo_state_segment()`), and the calls in
`plugin/commands/start.md`, `wrapup.md`, `health.md`
(`plugin/commands/wiring.test.sh`). PRD and tech design sit in this
folder.

## Facts to keep

- State file is user-global and git-free:
  `${XDG_STATE_HOME:-~/.local/state}/embo/session-state/<session_id>.json`.
  Tests point `XDG_STATE_HOME` at a temp dir; shell tests are sibling
  `*.test.sh` files run directly.
- Phases: `new` → `started` → `wrapping_up` → `wrapped_up`. No file or
  `new` renders `embo:○`; `embo:?` means only "cannot read the state".
- Hooks and the writer's callers exit 0 on any error and never print to
  stdout from a hook (it corrupts the harness channel).
- The `start` write must be a standalone Bash call, not part of a batch:
  batched, the auto-mode classifier refused it and the session silently
  stayed at `new`. start.md reads the phase back and retries once.
- A `start` call with the session id missing once wrote a file named
  after the sha and exited 0; the writer now enforces exact argument
  counts.
- Multi-line statusline output must use one print per row; a single
  `printf` with an embedded newline rendered as one row.
- A manually installed statusline runs the copy in the user's Claude
  config directory; embo's SessionStart refresh overwrites it with the
  active plugin's copy.
- Bracket ranges like `[!a-z0-9-]` are locale-dependent and can match
  uppercase; spell allowed characters out.
- health.md never had a jsonl reader; its check is new, not a switch.
- The plugin loaded in a session may not be this worktree's code. A
  test run here loaded another branch's plugin through `--plugin-dir`,
  whose `wrapup.md` has no `embo-session-state` calls. Before counting a
  run as live evidence, confirm the loaded command body contains the
  calls (see CLAUDE.md "Picking up local edits").

## Decisions

- `delta` subcommand and git-delta fast path cut: convenience only. The
  `/embo:start` fast path keys on `phase: started` and shows the plain
  `git log --oneline -10` + `git diff --stat HEAD` Batch A already runs.
- The state file replaces `session-identity.jsonl`; `/embo:start` is
  the only writer that sets `started`.
- Prune by mtime (14 days), on `start` only, skipped below 50 files.
- Writer values pass through `jq --arg`; a failed or empty jq run aborts
  the write and exits non-zero, leaving the file untouched.

## Done

- 1.0 Writer: path resolution, id safety, atomic merge-preserving write,
  `baseline`/`start`/`wrapup`/`resume`, prune — suite green.
- 2.0 Hooks: SessionStart writes the `new` baseline and preserves the
  phase on re-fire; UserPromptSubmit flips `wrapped_up` → `started`;
  registered in `hooks.json` with a jq test.
- 3.1 Wiring test asserts the start/wrapup/health calls.
- 3.2 `/embo:start` writes `started` — verified live in an interactive
  and a headless run (retry-on-`new` path not exercised).
- 4.1–4.3 `embo_state_segment()` with one jq read and no git call;
  `record_session_identity()` removed.
- 5.1 A repeat `/embo:start` keys on `phase: started` and runs only the
  two git commands plus the menu — verified live in a dogfood session.
- 5.2 Marker line removed; grep test confirms it appears nowhere in
  `plugin/`.
- 6.1 No jsonl write remains; `.gitignore` entry added defensively.

## Open

- [~] 3.3 `/embo:wrapup` calls `embo-session-state wrapup` — needs a live
  `/embo:wrapup` with the worktree's plugin actually loaded.
- [~] 3.4 `/embo:health` check flags a live session with no state file.
  Check 6 now calls `check` (3.6). Needs a `/embo:health` run with that
  command text loaded (merge into the dogfood branch, `/reload-plugins`).
- [X] 3.6 Writer `check <id>` prints `ok <phase>` / `missing` /
  `corrupt` (exit 0; non-zero on a bad id or argument count); health.md
  Check 6 calls it instead of `cat "$(…)"`, which prompted for
  approval. Writer 104/0 (14 cases red first), wiring 18/0. Live: this
  session → `ok started`, an id with no file → `missing`, no prompt.
- [ ] 3.7 `phase` with an unsafe id prints the error, then `new`, and
  exits 0: `die` inside `$(state_path …)` exits only the subshell. Same
  pattern in every `cmd_*`; `check` stops on it with `|| exit 2`.
- [~] 3.5 Full start → wrapup → prompt cycle updates the file — needs a
  live run of all three.
- [~] 4.4 Statusline renders two rows and the ▶/✓/○ glyphs — fix (one
  print per row) is in; needs the user's live confirmation.
- [~] 7.1 Writer exact argument counts and `progress` form (sets
  `wrapping_up` + step/total/label; `start`/`wrapup` clear it) — tests
  and code in, writer suite 83/0; a bad 3-arg call exits 2 live. Closes
  with 7.7–7.8.
- [~] 7.3 Statusline labels `embo:○`, `embo:wrapup 2/5 untracked`,
  `embo:?` for unknown phase/bad progress — tests and code in, suite
  21/0. Closes with 7.7.
- [X] 7.5 UserPromptSubmit hook leaves `wrapping_up` and its progress
  unchanged — hook-level case in `session-prompt-state.test.sh`, suite
  9/0. Passed on first run: the behaviour already existed (the writer's
  `resume` keeps `wrapping_up`), so no code change and no red run.
- [~] 7.6 `wrapup.md` calls `progress` per step; wiring suite 10/0.
  Closes with 7.7.
- [X] 7.9 jq-program injection fixed with `--arg`; 6 cases red before,
  green after. Review pass done with 7.11.
- [X] 7.10 Failed jq run no longer empties the file (tested with a
  failing jq stub). Review pass done with 7.11.
- [X] 7.11 Smaller review findings fixed, each with a test red first:
  the statusline shows `embo:?` for a newline in any field, `step 0`,
  `step > total`, or a step/total over 4 digits; the writer refuses
  step/total over 4 digits (verified: 2^64+1 was stored as 1 before);
  `wrapup.md` Step 1 skips only Step 3's compaction work and keeps its
  progress call; `start.md` says to quote a root with spaces after the
  tilde; the four-argument wiring test fails on zero matches and checks
  the first argument is the session id (these two branches were not
  run red); the PRD states that a padded `start <sha> <branch> "" ""`
  still passes the count. Suites: writer 85/0, statusline 32/0,
  wiring 17/0. The fix is merged into `dogfood/0.4-integration`, which
  the installed plugin reads; not yet exercised in a running session.
- [~] 7.7 Live: after `/embo:start` the statusline shows `embo:▶`;
  during `/embo:wrapup` it shows each step (user check). Start half
  passes: a dogfood session after `/embo:start` showed `embo:▶`
  (user-confirmed). Wrapup half not yet checked.
  Seen in the same session: `claude plugin list` showed embo read from
  the dogfood worktree, whose `wrapup.md` already had the 7.11 wording,
  yet `/embo:wrapup` loaded the older "skip Step 3 (compaction)" text.
  The bin wrapper and hook edits took effect without a reload; the
  command body did not. Before judging a live wrapup run, check which
  command text loaded (`/reload-plugins` or a new session may be
  needed).
- [ ] 7.8 Live: the statusline redraws between wrapup steps within one
  turn — Claude Code may redraw only on some events (user check).

### 8.0 Wrap-up visibly ends the session (FR-10, Story 5)

- [X] 8.1 `wrapup.md`: final step prints the banner; step 6 loses the
  "if work resumes" wording. Wiring suite 14/0. Live: a dogfood
  `/embo:wrapup` (another repo) ended with the banner, its carried-over
  items each naming their doc, and no menu (user-confirmed).
- [X] 8.2 `start.md` RESPONSE-STYLE: the wrap-up turn is the one
  exception. Same live run.
- [~] 8.3 `wrapup-guard.sh` + test, registered on `AskUserQuestion`.
  Suite 10/0 (red first). Plugin-only, like the closing check: the
  standalone installer registers neither. Closes with 8.5.
- [~] 8.4 `closing-check.sh` wrapped-up mode + tests; the log gains a
  `phase` field. Suite 37/0 (5 new cases red first). Closes with 8.5.
### 9.0 Context segment says "unknown", never 0, before a count exists

A new session already holds ~48k tokens (tools 21k, CLAUDE.md files
12.6k, system prompt 4k, MCP instructions 3.2k, hook text 2.5k —
`/context` in a fresh session), but Claude Code sends the statusline no
usage until the first reply (`current_usage` null; null or zeros after
`/compact` — code.claude.com/docs/en/statusline). The old `// 0`
fallback showed `0%`, which read as "empty".

- [~] 9.1 `ctx_usage_text`: `ctx —` and `—/<size>` while the count is
  missing or zero; `ctx N%` once it exists. Suite 27/0 (4 unit cases red
  first, plus a full-render case). Needs a live look at a new session.

- Not caused here: `install.test.sh` case 5b ("stale copy was
  refreshed") fails identically on unchanged `dogfood/0.4-integration`;
  tracked in the 032 task list.
- [~] 8.5 Live: `/embo:wrapup` in a dogfood session ends with the banner
  and no menu — confirmed. Open: a forced `AskUserQuestion` after it is
  refused, and a banner-less ending is refused. The live run needed
  neither hook, so neither refusal has been observed; check by asking
  for a menu right after a wrap-up, in the same turn.

### 10.0 Raw statusline data file and hook docs (FR-11)

Shipped always on with no PRD (`1b513ae`). FR-11 now describes it. Must
close before this work is published.

- [X] 10.1 Owner decided after seeing this session's real file: on by
  default, turned off by the flag file
  `${XDG_CONFIG_HOME:-~/.config}/embo/statusline-data-off`.
- [ ] 10.2 Remove the consumer's name from shipped code and comments
  (`plugin/statusline.sh`); describe it as an external consumer.
  [verify: code-only]
- [ ] 10.3 `docs/REFERENCE.md`: the data file (what, where, how to turn
  it off, prune); the hooks table lists `closing-check.sh`,
  `wrapup-guard.sh`, `session-identity.sh` and `session-prompt-state.sh`,
  with manual-install registration for each (the repo rule "manual steps
  alongside automation"). [verify: code-only]
- [X] 10.4 Implement 10.1's decision, tests first (`fffc7ba`).
  `save_cc_stdin` skips the write when the flag file exists. Two cases
  red first (flag via `XDG_CONFIG_HOME`, and the `$HOME/.config`
  fallback); statusline suite 35/0.
