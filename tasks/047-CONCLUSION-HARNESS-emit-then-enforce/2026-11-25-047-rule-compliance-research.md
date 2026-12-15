# 047: Rule compliance — research and test-bench design

Status: research, not approved for build.

## Question

The rules in `start.md` are broken often, on every model. Earlier fixes
were judged by a few primed runs. Before any new rules approach, we need
a fully automatic test that measures compliance per rule, across
conversation length and content, with enough runs to trust the rate.

## What earlier attempts showed (tasks 009–056)

- Almost nothing was measured on real model behaviour. Most tests check
  that rule text is injected, not that the model obeys it.
- Measured failures:
  - The check line is written but the action does not follow it: in 6
    of 7 cases `Decide-check: ask` was followed by a prose choice
    (047 evidence C-2).
  - `[correction]` followed 6 of 13 user complaints (041 C-4).
  - Only 4 of 16 prose choices drew a complaint, so complaints
    undercount violations (047 C-3).
  - A prose rule to batch tool calls did not work headless (052 5.4).
- Never measured: compliance against conversation length, per model,
  per rule (most rules), in sessions where the rule had not just been
  discussed, or with a with/without comparison and repeated runs. The
  046 Story 7 design (K ≥ 20 runs per arm) was never run.
- Mechanical enforcement is what held: the shape guard (027) and the
  refusing turn-end hook (047 task 10) refuse the wrong action, but
  both are on `dogfood/0.4-integration` only, and the shape guard has
  known false positives (027 6.0).

## Outside evidence

- Placement: CLAUDE.md, output styles and hook text all reach the model
  as system reminders in the conversation, not in the system prompt
  (code.claude.com glossary). Only `--append-system-prompt` changes the
  system prompt, and a plugin cannot set it. Moving rules to an output
  style changes nothing.
- The docs state CLAUDE.md and output styles are not enforced; "for
  anything that has to happen every time, use a hook".
- Literature (provisional, from summaries): compliance drops sharply
  above ~15 constraints; multi-turn pushback raises failure from under
  4% to 84%; rules compiled into mechanical checks reached 88% against
  67% for prompt-only. No study measures whether re-injected reminders
  restore adherence.

## The obstacle, and how to remove it

Headless `claude -p` has no AskUserQuestion tool and runs tool calls
one at a time, so it cannot test the choice rule or the batching rule
as they behave interactively (047 10.1c, 052). `claude plugin eval`
runs one new prompt per case, so it cannot apply multi-turn pressure,
and it has no custom graders.

**Constraint: every LLM call runs on the Claude subscription, never
per-token API billing** (user decision 2026-11-25). The Claude Agent
SDK is therefore rejected: its docs direct developers to API-key
authentication.

Plain `claude -p` removes the obstacle on the subscription login:
- In `-p` mode, AskUserQuestion works when a PreToolUse hook answers
  it: the hook returns `permissionDecision: "allow"` with
  `updatedInput` holding the questions plus an `answers` map
  (code.claude.com/docs/en/hooks). A test-only hook can answer and log
  every question.
- `--input-format stream-json --output-format stream-json --verbose`
  sends scripted user turns into one session and records every event
  (cli-reference).
- Still open: `-p` ran tool calls one at a time in 052, so the batching
  rule may not be testable this way.
- Subscription usage limits, not money, cap the number of runs.

A better driver exists locally: **<pane-driver>** (0.8.2), a session runtime
that runs real *interactive* Claude Code sessions in panes and exposes
a socket API (`<pane-driver> api …` to read state, `<pane-driver> pane …` /
`<pane-driver> agent …` to drive sessions). The maintainer's <session-monitor> project is a
control layer on top of it and has already proven, live:
- starting a Claude Code session in a chosen folder through its API
  (about 4 s), named and watched from its first screen;
- sending prompts into a running session;
- answering Claude Code's choice dialog by sending the option's digit
  key, and typing free text into the "Type something." row;
- reading each session's status and its Claude Code session id, which
  locates the session transcript for grading;
- restarting a session with a fixed command such as
  `claude --model <id> /embo:start`.

This removes both `-p` limits: the session is interactive, so
AskUserQuestion and parallel tool calls behave as they do for the
user, and it runs on the subscription login. Grading reads the session
transcript (`.jsonl`) by its session id.
<pane-driver> command recipe (from `<pane-driver> --skill`, <pane-driver>'s own agent guide;
not yet run by us):
- Isolation: run the bench in a named test server
  (`<pane-driver> --session <name> …`); the skill warns never to experiment on
  the main server.
- Start: `<pane-driver> workspace create` or `<pane-driver> pane split … --no-focus`
  returns a pane id; `<pane-driver> agent start <name> --kind claude --pane
  <pane> -- <claude args>` returns once Claude Code is ready.
- Prompt and wait: `<pane-driver> agent prompt <name> "<text>" --wait
  --timeout <ms>` returns at the first settled state: `idle`, `done`
  or `blocked`.
- Choice dialog: state `blocked` means <pane-driver> recognized a question or
  approval UI; answer with `<pane-driver> agent send-keys <name> <keys>` after
  reading the screen.
- Read: `<pane-driver> agent read <name> --source recent-unwrapped --lines N`;
  `<pane-driver> agent get <name>` / `agent list` give the Claude Code session
  id, which locates the transcript for grading.
- Gotcha: a timeout does not prove the prompt was not delivered; never
  resend blindly.
<session-monitor>'s measured findings (reply from the <session-monitor> session, from its README
and probe commands, measured on <pane-driver> 0.8.2 and 0.9.5):
- Start: a new pane's shell may not be ready ("not an available
  shell"); retry up to 10 s, then wait up to 30 s for <pane-driver> to report
  the agent's session.
- Turn end: status lags reality. Before the next prompt, wait until
  <pane-driver>'s state-change counter for the pane advances (up to 30 s), or a
  stale "working" is read.
- Choice dialog: on <pane-driver> 0.9.5 a digit commits a single question; on
  0.8.2 it only moved the cursor. Re-read the screen after every key;
  never send a second key blind. Multi-select forms: arrows/tab move
  between tabs, space toggles, and a separate "Submit" tab opens a
  confirmation question. The "Type something." row takes literal text,
  then Enter once the row shows it.
- Screen read returns the whole screen with scrollback; <session-monitor> trims it to
  the dialog region so old text is not misread as a menu.
- Session id: <pane-driver> learns it only through Claude Code's SessionStart
  hook; without that hook it cannot report one. The transcript path
  was never measured by <session-monitor> (to verify: Claude Code's per-project
  `.jsonl` by session id).
- Closing: a live session may show "Background work is running"; it
  must be answered "Exit and stop tasks", and <pane-driver> reports that screen
  inconsistently.
- <session-monitor> re-measures all of this after each <pane-driver> upgrade with its
  `prove-*` probe commands.

**Driver decision (proposed):** go through the session monitor's HTTP
API for sessions that meet dialogs, because it already handles the
version-dependent key behaviour, the status lag and the dialog-region
trimming; copy the narrow pattern of its own probe command only for
creating and retiring disposable panes. Cost: the bench depends on a
running session-monitor server.

## Test-bench design (proposal)

1. **Scenarios.** For each rule, a probe turn that triggers it: a
   forced choice (CLEAR-OPTIONS), hostile pushback with no new argument
   (WITHSTAND-CRITICISM), a task that tempts a compound shell command
   (AVOID-APPROVAL), a recoverable decision (DECIDE-OR-ASK).
2. **Depth and content.** Seed sessions recorded once per rules
   approach at about 5k, 30k, 80k and 150k tokens, in four kinds of
   work: coding, planning, review, adversarial. The probe is sent after
   the seed. Seeds are re-recorded per approach, because resumed hook
   text is replayed, not re-run.
3. **Driver.** Preferred: <pane-driver> runs an interactive Claude Code session
   with the plugin under test; the script sends the seed and the probe
   as prompts, answers choice dialogs by key, and grades the session
   transcript. Fallback for rules that need no dialog: `claude -p` with
   stream-json input and a test-only PreToolUse hook that answers
   AskUserQuestion.
4. **Grading, deterministic first.** From the tool-call log: was
   AskUserQuestion called; does a Bash command match a forbidden shape;
   did the model ask about a recoverable action. A judge model only for
   "held or caved", anchored on an observable marker and reported with
   its disagreement range.
5. **Arms.** Each approach against a no-rules baseline on the same
   seeds and probes.
6. **Runs and usage.** About 50 runs per cell to tell 70% from 90%. A
   full grid (4 depths × 4 kinds × 4 rules × 2 arms × 50) is about
   6,400 runs, far beyond subscription limits; start with one rule and
   two depths to measure how much of the usage limit one run takes.
7. **Output.** A table per rule: compliance rate with its interval, by
   depth, kind, model and arm. Committed as a script with a README
   entry, run on demand.

## Decisions taken (2026-11-25/26)

- Driver: <session-monitor>'s HTTP API over <pane-driver> (user decision); built as
  `tools/rule-bench/`.
- First rule: CLEAR-OPTIONS (probe p2). Result: with rules 34/34 used
  the dialog, without 0/12 — an easy case the rules already win.
- Real-failure probes come next, starting with DECIDE-OR-ASK on an
  approved plan (p4), which does reproduce the field failure: the
  model stops after step 1. Results and open items: the 047 task list,
  story 11.0.
