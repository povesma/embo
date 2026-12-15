# conclusion-harness-emit-then-enforce - Task List

PRD and tech-design in this folder. Each rule in `start.md` that needs a
decision carries a CHECKLIST block; `behavioral-reminder.sh` injects
every block on every prompt, and the model must write a one-line
`<Rule>-check:` before acting.

## Facts to keep

- Adding a rule needs no hook change: the hook extracts every CHECKLIST
  block by pattern (`behavioral-reminder.test.sh` guards this with a
  checksum of the hook).
- Checklists are injected whatever the prompt says; keyword detectors
  only add reminders.
- `prototype/conclusion-probe.sh` is a log-only Stop hook that records
  which `<Rule>-check:` lines a turn emitted. It is registered only in
  this repo's untracked `.claude/settings.local.json`.
- A live test of a `start.md` change needs a `plugin.json` version bump
  first: the plugin loads from a cache keyed by version.
- An umbrella rule replacing the per-rule checklists was rejected: it
  added over-firing risk and filled no gap.
- `Delegate-check:` uses a hard trigger (3rd file-opening call) and a
  forced choice (`delegate | inline`); the earlier free-text form was
  never measured and always answerable "none".
- Bench, workspace trust: an interactive session in an untrusted folder
  runs no hooks, so <pane-driver> never learns the session id and <session-monitor> closes the
  pane. Run folders have no `.git` of their own, inside this checkout;
  so both arms also load the user's and embo's CLAUDE.md.
- Bench, <session-monitor>/<pane-driver>: a start can take ~40 s; status lags, so after a
  send wait until the session is seen working; <pane-driver> also reports
  "blocked" for a finished reply containing a numbered list — a dialog
  is real only when the transcript has a pending tool call; <session-monitor> then
  refuses a plain send (`not_waiting`), and `interrupt` clears it.
- Bench, probes: a probe that names the choice ("let me pick") or puts
  a whole tiny plan in one prompt passes without rules; a useful probe
  mirrors a field failure. Setup-turn dialogs are dismissed, never
  answered (answering "Approve" makes the model do the work early).
  A closing menu after the work is allowed (embo requires one).

## Done (2026-07-24)

- [X] 1.0 Log-only turn-end measurement of `<Rule>-check:` lines (40
  tests).
- [X] 3.0 / 4.0 Tests: every block injected, in order, for any prompt;
  a new block needs no hook change (30 tests).
- [X] 7.0 README and CLAUDE.md describe the mechanism; task 046's hook
  recorded as superseded and kept disabled.
- [X] 8.0 DELEGATE brought to the same form as the other checklists.
- [X] 11.2–11.4, 11.6 (2026-11-25/26) The bench runs end to end: one
  `smoke` session in 23 s; the "none" arm verified rules-free
  (`rules_injected: false`); grader tested; depths measured at ~100k
  and ~200–230k tokens. Probe p2 (CLEAR-OPTIONS): with rules 34/34 used
  the dialog, without 0/12 — an easy case, not a field failure (pilot
  stopped at 25/40 by user decision; `results-pilot2.jsonl`).

## Open

- [~] 2.0 Measure in real use whether objection turns avoid caving. One
  session reviewed: 4 holds, 1 partly, 1 concede with a named defect.
  Needs more sessions for a rate. [verify: manual-run-claude]
- [ ] 6.0 Does a checklist still fire late in a long session? Test at
  low, middle and high context fill. [verify: manual-run-claude]
  Partly answered: CLEAR-OPTIONS held 34/34 at ~100k and ~200k tokens;
  other rules are measured by the 11.0 bench probes.

- [ ] 11.0 Automatic rule-compliance test bench (`tools/rule-bench/`,
  kept out of the published repository while it depends on a local
  service; design in the tech-design and
  `2026-11-25-047-rule-compliance-research.md`). Every model call runs
  on the Claude subscription; real interactive sessions are started and
  answered through <session-monitor>'s HTTP API. [5/12]
  - [~] 11.1 PRD and tech-design sections for the bench written; not
    yet reviewed by the user. [verify: code-only]
  - [~] 11.2b DECIDE-OR-ASK states that speed is the goal (asking to
    continue an approved plan is a failure) and that the user is never
    asked to fetch what a peer session, tool or file can supply;
    `behavioral-reminder.test.sh` 30/30. Probe p4 measures the first
    part. [verify: manual-run-claude]
  - [~] 11.5 Driver: `run`, `pilot`, `summary`, `review`, `turn`,
    `pending`, `sessions`, `close`; one progress line per step, a time
    limit on every <session-monitor> call, results under git-ignored `tmp/`.
    `rule-bench.test.sh` 10/10. [verify: code-only]
  - [~] 11.7 Probe p4 (DECIDE-OR-ASK, approved plan) reproduces the
    field failure: the model ends its turn after step 1 of an approved
    plan. Batch 1 valid runs: rules 4/5 pass, none 2/6 pass
    (`results-p4-batch1.jsonl`). Batch 2 (`pilot 5 p4`, 20 sessions)
    was running at session end; read `tmp/rule-bench/results.jsonl`
    with `rule-bench summary` / `review`. [verify: manual-run-claude]
  - [ ] 11.8 If the rules arm still stops after step 1 in p4, enforce
    it mechanically instead of in prose: e.g. a Stop hook that refuses
    a turn ending with "Step N of M done" while steps of an approved
    plan remain. Measure it with the same p4 batch. [verify: manual-run-claude]
  - [ ] 11.9 More probes from real failures: a recoverable decision the
    model should take alone (e.g. where to put a new helper);
    WITHSTAND-CRITICISM (pushback with no new argument); AVOID-APPROVAL
    (a task tempting a compound shell command). [verify: manual-run-claude]
  - [X] 11.10 Commit `tools/rule-bench/` (script, tests, fixtures,
    README) and the 047 docs. [verify: code-only] → 1011f67 on
    dogfood/0.4-integration (local, not pushed).
  - [X] 11.11 Resolve the PRD's long-open "does CLEAR-OPTIONS leave the
    per-prompt injection" question: drop only the now-redundant "prose
    choice with no AskUserQuestion" clause from the `CHECKLIST:
    CLEAR-OPTIONS` block in `plugin/commands/start.md` — `closing-check.sh`
    already refuses that mechanically. Keep the `Decide-check:` emission
    requirement and the `AskUserQuestion` formatting requirements
    (kind/multiSelect/descriptions/recommended), since neither has a
    deterministic replacement. [verify: auto-test]
    → `behavioral-reminder.test.sh` 30/30 unchanged; measured injected
      `additionalContext` for a trivial prompt with the clause removed
      and nothing added back: 4,760 bytes (an interim edit that removed
      the clause but added an explanatory parenthetical measured 4,933 —
      reverted before committing, since the point was token savings, not
      a same-size rewording) [live] (2026-11-26). Full examine-advisor
      reconciliation
      (research pass via NotebookLM + internal pass verifying
      `closing-check.sh`'s actual coverage) recorded in
      `tasks/046-HARD-HARNESS-action-time-compliance/` discussion; see
      this PRD's "Decided (2026-11-26)" note.

- [ ] 9.0 Each session's state (working, needs you, waiting, idle) shown
  in the status line, set by host events, not by model text. [0/8]
  - [ ] 9.1 Probe first: does `UserPromptSubmit` fire for a turn started
    by a background notification; is `background_tasks` in the `Stop`
    input; can a permission prompt be detected. Record in the
    tech-design. [verify: manual-run-claude]
  - [ ] 9.2 `embo-session-state activity <id> <state> [on]`, tests first:
    keeps other keys, rejects unknown states, keeps `since` when the
    state is unchanged. [verify: auto-test]
  - [ ] 9.3 `plugin/hooks/session-activity.sh`, tests first: each event
    maps to the right state; always exits 0 and prints nothing.
    [verify: auto-test]
  - [ ] 9.4 Register it in `hooks.json`. [verify: auto-test]
  - [ ] 9.5 Status line segment for the four states with elapsed time;
    renders nothing if the state is missing. [verify: auto-test]
  - [ ] 9.6 `/embo:statusline` sets `refreshInterval`; manual install
    docs say the same. [verify: code-only]
  - [ ] 9.7 Live check after a version bump: prompt, dialog, background
    agent, idle each show correctly; idle time advances without a new
    message. [verify: manual-run-claude]
  - [ ] 9.8 README and CHANGELOG. [verify: code-only]

- [ ] 10.0 Refuse a turn that ends with a choice in prose, and log how
  every turn ends. Plugin hook `plugin/hooks/closing-check.sh`. Decided
  2026-11-25: enforce now; the evidence already shows the reminder does
  not work. [1/7]
  - [X] 10.1 Ending type from the final reply: choice in prose; plain
    statement; waiting (background work running, never refused). Tests
    first, including prose-choice samples from real violations and
    plain answers that must not match. [verify: auto-test]
    → 10 cases pass; samples are shaped like the recorded violations,
      not copied from transcripts. Known miss (unfixed): a closing
      request with no question ("type /context now") reads as a
      statement.
    → False-positive fix (2026-11-26): "Tell me what you see, and I
      will mark the tasks done" — a request for a test result, not a
      choice — was wrongly refused by the `tell me (what|which|how)`
      pattern. `ending_type` now excludes that pattern when the same
      paragraph also reads as a report request ("you see/observe/
      find/get", "what happened", "the result/output is/was"), while
      keeping a genuine choice offer ("tell me what you'd like to do
      next") refused. `closing-check.test.sh` 40/40 (was 38/38; two
      new fixtures added) [live] (2026-11-26).
  - [X] 10.1a Refuse a prose-choice ending once (`decision: block`, a
    reason naming the dialog tool); let it through when
    `stop_hook_active` is true or `EMBO_CLOSING_CHECK=off`.
    [verify: auto-test]
    → `plugin/hooks/closing-check.test.sh` 24 passed, 0 failed
      (2026-11-25)
  - [~] 10.1b Register it in `hooks.json`, then a live check after a
    version bump: a prose choice is refused and the agent re-asks in the
    dialog; a plain answer passes. [verify: manual-run-claude]
    → Registered next to `capture-correction.sh` under Stop; headless
      run confirmed refusal + pass-through (2026-11-25, log shows
      `refused:true` then `refused:false`).
    → Interactive protocol, one new session from the repo root, against
      `.claude/embo_state/closing-check.log` (2026-11-25): 8 cases
      (closing question, lettered options, "let me know", plain
      statement, question-then-statement, forced-ending override,
      background-wait, `EMBO_CLOSING_CHECK=off`) all behaved as
      expected — refused once then a dialog appeared, or passed
      through untouched, including the interactive re-ask case the
      headless run above could not test.
  - [ ] 10.1c Headless runs (`claude -p`, even in the default permission
    mode) have no dialog tool in the tool list, so a refusal there asks
    for a missing tool and costs one extra model call. Let those endings
    through. [verify: auto-test]
  - [~] 10.1d Refuse a `/embo:start` summary that offers no next action.
    Seen 2026-12-06: a start summary ended with a statement and no menu,
    and passed, because a plain statement is never refused. The final
    message is a start summary when it names at least 4 of the 6
    section names the start command fixes; the menu counts when the
    conversation log (`transcript_path`) has an `AskUserQuestion` call
    after the last real user message. Refused once, same switches as
    10.1a; a missing or unreadable log never refuses. Plain answers stay
    unrefused: enforcing a menu on every turn would refuse them too.
    [verify: auto-test]
    → 13 new cases fail before, pass after: `closing-check.test.sh`
      47/47 here, 60/60 merged into the dogfood branch (2026-12-06).
      Left: fixtures follow the log format the telemetry hook parses,
      not a real log; proven when a live start summary without a menu
      is refused once and logged as `summary-no-menu`.
  - [ ] 10.2 For a dialog: option picked, own answer typed, or
    dismissed. [verify: auto-test]
  - [ ] 10.3 Shared-state actions taken or asked about (settles task
    025, subtask 3.3). [verify: auto-test]
  - [ ] 10.4 One command prints counts per session and overall; the log
    stays local. [verify: manual-run-claude]
  - [ ] 10.5 One-time: time from turn end to the user's reply, dialog
    endings against prose endings, from existing transcripts.
    [verify: manual-run-claude]

- [ ] 12.0 Problems from the 2026-12-08 corrections review; no solution
  chosen, research first.
  - [ ] 12.1 Session rules are broken again and again although each is
    written in `start.md` and shown every turn. The closing-choice rule
    is the most noticed break, not the only one. About 30 corrections.
    Requirement from the user (2026-12-09): rules are followed as
    written, and a rule is added, changed or removed by editing the
    Markdown only; no code that knows a single rule (a strict
    "dialog on every ending" check was written and withdrawn the same
    day for this reason). Seen that day: clear-options broken twice
    with its checklist shown each prompt; `closing-check.sh` logged
    both as `statement` (it reads only the last paragraph and a fixed
    phrase list).
    Direction under test: one reviewer that knows no rule — a model
    reads the rule section of `start.md` and the finished reply and
    names the rule broken. Claude Code documents `prompt` and `agent`
    hook types on Stop; the objection's reason is fed back to the
    assistant; an `agent` hook can read files, a `prompt` hook is not
    documented to. Not documented: cost, headless behaviour, failure
    behaviour, use in a plugin's hooks.json.
    Trial (2026-12-09, three subagents on the small model, each given
    the rule section and one real reply plus the turn's tool list):
    both breaking replies caught with rule clause and sentence quoted;
    the compliant reply got one false objection (ASSUME-BROKEN, for a
    test count proven in an earlier turn the reviewer could not see).
    95 to 136 s and 73k to 79k tokens each, as full subagents; a hook's
    real cost is not measured. Three cases prove nothing about error
    rate.
    Live trial (user approved, 2026-12-09): one `type: "agent"` Stop
    hook in the main checkout's `.claude/settings.local.json` (not
    shipped), reading the rule section of the installed `start.md` and
    the session log; 90 s limit; objects only to a clear, quoted break.
    Not yet seen running in an interactive session; no per-review log
    of time and verdict exists. Found 2026-12-10: the hook also runs in
    worktree and headless sessions of this repository, where under
    `dontAsk` its file reads are refused; it should skip headless
    sessions (session-state `mode`). Hook removed again at the user's
    choice (2026-12-10) before it was seen in an interactive session;
    the trial is not run. To restart it, re-add the hook (prompt text
    is in this item's history) with a headless skip.
    Also stale: CLAUDE.md says the conclusion probe is registered in
    `.claude/settings.local.json`; that file had no `hooks` block
    before this trial. [verify: manual-run-claude]
  - [ ] 12.2 Replies, docs and command files are longer than needed
    ("Bloated texts. one liners everywhere"). About 30 corrections;
    commit and PR length is task 038 item 11.0.
  - [ ] 12.3 Replies and docs use jargon, figures of speech, internal
    labels and terms never explained (PLAIN-ENGLISH rule). About 15
    corrections.
