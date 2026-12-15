# 047: Conclusion Harness (emit-then-enforce) — Technical Design

**Status:** Draft
**PRD:** [2026-07-24-047-conclusion-harness-prd.md](2026-07-24-047-conclusion-harness-prd.md)
**Created:** 2026-07-24

## Overview

Make behavioral rules reliable by having the agent **emit its own
conclusion artifact** for whatever rule governs the current turn, then
act consistently with it. The POC proved this works **only when the
artifact's trigger is re-injected into context every prompt** — prose
alone decays and loses to already-re-injected rules.

**Honest scope statement (added after clean-context critique):** as
scoped in Layers 1–2, this system provides **no deterministic
enforcement** — it is prompting (the same category as any prose rule)
plus a re-injection aid. It does NOT meet embo's "Enforce, Don't Ask"
standard until Layer 3 (the Stop-hook consistency check) is built and
turned on. The words "harness"/"enforce" are aspirational until then.
The POC that motivated this is **author-primed and uncontrolled** (see
PRD open items) — suggestive, not proof.

**The umbrella covers ONE rule class only.** It generalizes the
single-rule result (`Objection-check` for WITHSTAND-CRITICISM) for
**user-prompt-triggered** rules — rules whose trigger is visible in the
user's message. **Model-action-triggered** rules (e.g. DATA-ACCESS,
which fires on the model's own future Bash command) CANNOT be served by
the UserPromptSubmit injection path — a prompt-time hook cannot see a
command the model has not issued yet. Those rules need the Stop-hook
transcript-scrape (Layer 3) as their **primary** mechanism, not an
optional add-on. This is a two-mechanism design, not one umbrella.

This design generalizes the single-rule result into a **two-layer
umbrella (for prompt-triggered rules)**:
1. **Umbrella mechanism (automatic, one place):** a single meta-rule
   states the emit-a-conclusion contract for *all* rules; the existing
   `behavioral-reminder.sh` auto-injects every rule's trigger line each
   prompt.
2. **Per-rule trigger line (irreducible minimum):** each enforced rule
   supplies only a one-line `CHECKLIST:` block — its trigger + decision
   axis — not the full mechanism.

Result: adding enforcement to a rule = adding one checklist line; the
mechanism is never rewritten per rule.

## Current Architecture (RLM/code-verified)

All facts below were confirmed against code on 2026-07-24, not inherited.

- **`plugin/hooks/behavioral-reminder.sh:114`** — a UserPromptSubmit
  hook extracts EVERY `CHECKLIST:` region from `commands/start.md` by
  pattern (`awk '/^\[.*checklist/ … /<!-- \/CHECKLIST -->/'`) and injects
  them **verbatim, unconditionally, every prompt** as `additionalContext`.
  This is the re-injection engine the POC relied on; it already
  auto-discovers checklists — no per-rule hook edit is needed.
  *(verified: read lines 95–121)*
- **`behavioral-reminder.sh:20–90`** — the hook ALSO has weighted
  keyword detectors (`CRITICISM`, `IMPL_REQUEST`, `GIT_REQUEST`, each
  with a threshold) driving conditional one-liner reminders (line 123).
  **These are brittle:** the `CRITICISM` detector scored **0** on the
  real POC objection "why the tech design is so big?" *(verified by
  running the detector's awk on that string, 2026-07-24)*. So the POC
  artifact fired from the **unconditional** checklist, not the detector.
- **`commands/start.md`** — the single source of truth for rule text and
  checklist blocks. Rules with reliable behavior (RESTATE-CORRECTION,
  CLEAR-OPTIONS, DELEGATE, and now WITHSTAND-CRITICISM) are exactly the
  ones with a `CHECKLIST:` block. *(verified: grep of `CHECKLIST:`)*
- **Hook visibility (from claude-code-guide, 2026-07-23):**
  UserPromptSubmit/PreToolUse hooks see the user prompt / tool input but
  NOT the agent's message text; only the `Stop` hook receives
  `last_assistant_message`. So *checking* that an artifact was emitted
  (vs merely prompting for it) can only happen at Stop.

## Past Decisions (relevant)

- **Task 039 (rule-salience):** established that injecting a rule's
  operative TEXT beats naming it — recall drops atypical clauses. The
  checklist mechanism is 039's; 047 extends it with the emit-a-conclusion
  contract. *(referenced in behavioral-reminder.sh:100)*
- **Task 046 (regex harness):** the superseded approach — external regex
  detection of violations. Disabled, kept on branch. 047 replaces its
  intent (make rules stick at action time) with model-emits-conclusion.

## Proposed Design

### Layer 1 — the umbrella meta-rule (RULE:EMIT-CONCLUSION)

One new rule in `start.md`, with its own always-injected checklist,
stating the general contract:

> For any active rule that governs THIS turn, before acting emit one
> line: `<Rule>-check: <decision from that rule's axis> — <specific
> reason>`. A bare compliance claim with no specific reason is a
> violation. If several rules govern, emit one line each.

The umbrella carries the *mechanism* (emit, be specific, one line per
governing rule). It does NOT know any rule's trigger — that is Layer 2.

### Layer 2 — per-rule trigger lines

Each enforced rule keeps a one-line `CHECKLIST:` block giving ONLY:
- **trigger** — the condition under which the rule governs a turn
  (e.g. "the user objects/challenges/questions/corrects");
- **decision axis** — the allowed values (`hold | concede | partly`).

The full "how to comply" prose stays in the rule body (read once at
session start); the checklist is the salient, re-injected trigger.
`Objection-check` (already shipped this session) is the reference
instance.

### Why unconditional injection (not detector-gated)

Enforcement MUST NOT depend on the keyword detectors. They are
deterministic and miss paraphrase (proven: 0 on the real objection); a
missed detection = a silently unenforced rule, the exact failure 047
eliminates. All trigger lines are injected every prompt; the **model**
decides which rule applies (intelligence in the model), the **hook**
guarantees the trigger line is present (determinism in the injection).
Accepted cost: per-prompt payload grows with rule count (see
Performance).

### Layer 3 (optional, later) — Stop-hook consistency check

Prompting (Layers 1–2) makes the artifact fire; it does not *prove* it
did. A `Stop` hook can read `last_assistant_message`, and — for governed
turns — verify the artifact was present and consistent with the action,
logging misses. This is the ONLY place assistant text is visible to a
hook. Measure-only first (the `conclusion-probe.sh` prototype already
does this shape); enforce (block-and-continue) only if measurement
justifies it. Out of scope for the first tasks; kept as the path.

### Data contract — a checklist block

```
<!-- CHECKLIST:<RULE-NAME>
     Injected verbatim every prompt by behavioral-reminder.sh. -->
[<RULE-NAME> checklist] <trigger>: FIRST emit `<Rule>-check: <axis>
— <specific reason>`, then act consistently. <one-line do/don't>.
<!-- /CHECKLIST -->
```
Contract with the hook: the injected line MUST start with `[` and the
block MUST end with `<!-- /CHECKLIST -->` (the awk keys on both). No hook
change is needed to add a rule — this is the genericity guarantee.

## Verification Approach

| Requirement | Method | Scope | Expected Evidence |
|---|---|---|---|
| FR-1: umbrella meta-rule emits a conclusion for a governed rule | `manual-run-claude` | integration | JOINT evidence, not one run: Story 2 un-primed fresh-session run (governed turn emits `<Rule>-check:` unprompted) + Story 1 Stop-hook emit-rate logged across multiple real sessions. A single anecdotal run does NOT satisfy FR-1. |
| FR-2: adding a rule = one checklist block, zero hook change | `auto-test` | unit | new block is extracted by the hook's awk; `behavioral-reminder.sh` unchanged (diff-guard) |
| FR-3: all trigger lines injected unconditionally (no detector gate) | `auto-test` | unit | hook output contains every checklist regardless of prompt keywords |
| FR-4: reliability under LONG context (the open PRD caveat) | `manual-run-claude` | integration | objections late in a long session still emit the artifact |
| FR-5: (optional) Stop-hook logs artifact presence+consistency | `auto-test` | unit | synthetic Stop JSON → NDJSON row (prototype tests) |

Methods per `/embo:test-plan`.

## Umbrella-vs-per-rule decision gate (added 2026-07-24)

The umbrella (`RULE:EMIT-CONCLUSION`) is an ABSTRACTION over per-rule
checklists. It is only justified if it performs **at least as well** as
individual per-rule checklists. If measurement (Story 1) shows the
umbrella fires the correct artifact LESS reliably than per-rule
checklists — e.g. it causes the over-firing observed live (one generic
contract making the model emit ill-fitting `<Rule>-check:` lines on
non-governed turns) — then **KISS wins: keep individual per-rule
checklists and drop the umbrella.** The per-rule form is already proven
(WITHSTAND fired correctly; the umbrella has NOT been tested). The
umbrella is a maintenance-convenience bet, not a reliability bet, and
must not be adopted if it costs reliability. Story 5 (umbrella rollout)
is CONDITIONAL on this gate passing.

## Trade-offs

1. **Per-rule checklists only (no umbrella)** — proven, but duplicates
   the mechanism text per rule; the maintenance burden the user rejected.
2. **Fully generic umbrella, no per-rule lines (Recommended-against)** —
   degrades to "reason about the rules," the vague prose that was already
   violated this session. Rejected: a rule with no declared trigger forces
   the model to guess applicability — the unreliable behavior we replace.
3. **Umbrella mechanism + per-rule trigger line (CHOSEN)** — one meta-rule
   for the mechanism, one irreducible line per rule for its trigger.
   ~90% automatic; the per-rule line is the genuine minimum (only the rule
   author knows its trigger).

## Implementation Constraints

- No hook rewrite to add a rule (the auto-discovery awk already
  generalizes). Adding the umbrella meta-rule is a `start.md` edit +
  its checklist; per-rule adoption is one checklist block each.
- Every live test of a `start.md` change requires a **`plugin.json`
  version bump** — the plugin loads from a version-keyed cache, and a
  working-tree edit does not reach a running session otherwise (this bit
  the POC twice; documented in the PRD).
- `set -uo pipefail`, fail-open: a checklist that fails to extract must
  not break the hook (existing `|| true` guards hold).

## Files to Create/Modify

**Modify:**
- `plugin/commands/start.md` — add `RULE:EMIT-CONCLUSION` (umbrella) +
  its checklist; ensure each rule to be enforced has a one-line trigger
  checklist (WITHSTAND-CRITICISM done).
- `plugin/.claude-plugin/plugin.json` — version bump per live test.
- `plugin/hooks/behavioral-reminder.test.sh` (if present) or create —
  assert unconditional multi-checklist extraction (FR-2/FR-3).
- `README.md` — document the mechanism (task 7.1).
- `CLAUDE.md` — dev-only meta note; must NOT become a second home for
  behavioral rules (CLAUDE.md "not a deliverable" constraint). Scope the
  note to "this dev repo builds mechanism X"; the rule text stays in
  start.md. (task 7.2)

**Reference (already present):**
- `tasks/047-.../prototype/conclusion-probe.sh` + tests — the Layer-3
  Stop-hook measurement shape, for later.

**No change:** `behavioral-reminder.sh` — its auto-discovery already
supports arbitrary checklists; changing it would break the genericity
claim. Adding rules must require zero edits here (diff-guarded in FR-2).

## Rollback Plan

All changes are `start.md` prose + a version bump. Revert = `git checkout`
the rule file and drop the bump; no state, no migration. The 046 harness
is already disabled independently.

## Open items (from the clean-context critique, 2026-07-24)

- **Priming confound (critical, gates everything).** The POC was
  author-primed and same-session. The core causal claim ("re-injection,
  not prose, fires the artifact") is unproven until a fresh un-primed
  session tests it. **Measurement (Layer 3) must precede umbrella
  rollout** — do NOT write `RULE:EMIT-CONCLUSION` into the shared
  start.md and adopt more rules before the existing WITHSTAND checklist
  is measured across fresh sessions.
- **Payload-growth salience.** Unconditional injection makes the
  re-injected block LARGER as rules are added — risking the same
  salience-decay-to-volume failure this mechanism fixes, moved up one
  level. No N-budget is set. Needs a size bound / experiment before mass
  adoption. (tech-design "accepted cost" was too glib.)
- **Over-firing (observed live).** The always-present `Objection-check`
  was applied to a habit-correction turn it does not govern. Trigger
  lines must be discriminating; the umbrella needs artifact *selection*
  (which rule governs), not just emission.
- **Action-triggered rules** (DATA-ACCESS class) are NOT covered by
  Layers 1–2; they need Layer 3 as primary. Any "covers all rules" claim
  is scoped to prompt-triggered rules only.
- **Long-context durability** (FR-4) remains open as before.

**Sequencing correction:** Layer 3 (measurement) moves BEFORE the
umbrella rollout in the task order. The tasks doc is re-sequenced
accordingly.

## Status visibility (PRD §Status visibility)

The session's activity is written to the per-session state file by
hooks and rendered by the status line. No model text is involved.

**S-1 State model.** A new key `activity` in the state file, separate
from the lifecycle key `phase`:

| `activity.state` | Meaning | Set by |
|---|---|---|
| `working` | a turn is running | `UserPromptSubmit`; `PostToolUse` of the choice dialog; first tool call of a turn that started without a prompt |
| `needs_you` | a choice dialog is open | `PreToolUse`, matcher `AskUserQuestion` |
| `waiting` | turn ended, background work still running | `Stop`, when its `background_tasks` input is non-empty |
| `idle` | turn ended, nothing running | `Stop`, when `background_tasks` is empty or absent; `SessionStart` |

`activity` also holds `since` (epoch seconds of the last state change)
and, for `waiting`, `on` (count of tasks and the first task's type).

**S-2 Writer.** `embo-session-state` gains one subcommand,
`activity <id> <state> [on]`. It uses the existing merge-write, so every
other key is preserved and the write is atomic. It rejects any state
outside the four above. It does not change `since` when the state is
unchanged, so repeated `working` writes do not reset the timer.

**S-3 Hook.** One new script, `plugin/hooks/session-activity.sh`,
registered for the events in S-1. It reads the hook input from stdin
(`session_id`, `hook_event_name`, `tool_name`, `background_tasks`),
maps it to a state, and calls the writer by explicit path (a hook does
not have the plugin's `bin/` on its PATH). It always exits 0 and prints
nothing: a failed status write must never block a turn or a tool call.

**S-4 Renderer.** `statusline.sh` gains an activity segment at the
start of row 2, read from the same state file as the stage segment:

- `working` — a plain marker.
- `needs_you` — "NEEDS YOU", highlighted.
- `waiting` — "WAITING on N job(s)" plus elapsed time.
- `idle` — "IDLE" plus elapsed time, in the strongest highlight the
  status line uses. This is the state that must not be missed.

Elapsed time is `now - since`, computed at render time. A missing or
unreadable `activity` renders nothing (same degrade rule as the stage
segment).

**S-5 Refresh while idle.** The status line re-runs on each assistant
message, which stops when the session is idle or waiting. The
`/embo:statusline` setup therefore sets `refreshInterval` so the
elapsed time advances and a state change made by a hook appears without
a new message.

**Design decisions and their reasons:**

- *Separate key, not new `phase` values.* `phase` is the session's
  lifecycle (new, started, wrapping up) and the start command's fast
  path keys on it. Activity changes many times per turn; mixing the two
  would break the fast path.
- *Hooks, not a line the model writes.* Field evidence in the PRD shows
  a required line is written and then not acted on. A hook cannot be
  skipped.
- *A prose question at the end of a turn shows as `idle`.* The hook
  cannot read intent, and the state is true: nothing happens until the
  user types.
- *No predicted finish time.* Only elapsed time is shown; a prediction
  would be a guess.

**Open points (must be settled by the first subtasks, not assumed):**

1. Which event marks "working" for a turn started by a background
   notification or a teammate message. `UserPromptSubmit` may not fire
   for those. Fallback: set `working` on any tool call when the current
   state is `waiting` or `idle`. Cost: one small write per tool call
   after a wake-up; to be measured.
2. Whether a permission prompt (the host asking the user to approve a
   tool call) can be detected and shown as `needs_you`.
3. Whether `background_tasks` is present in the `Stop` input on the
   installed Claude Code version. If absent, `waiting` cannot be told
   from `idle` and both show as `idle`.
4. The `refreshInterval` value: short enough to feel current, long
   enough not to load the machine with several sessions open.

**Verification:**

| Claim | Method |
|---|---|
| The writer preserves other keys and rejects unknown states | unit tests beside the existing writer tests |
| The hook maps each event to the right state and never blocks | fixture tests: piped hook inputs, assert state file and exit 0 |
| The renderer shows each state and degrades silently | fixture tests on `statusline.sh` with prepared state files |
| States change correctly in real use | live session: prompt, dialog, background agent, idle; read the status line at each step |

## Rule-compliance test bench (PRD §Automatic rule-compliance test bench)

**Components.**
- `tools/rule-bench/` (repo tooling, not shipped in the plugin): a
  driver script, scenario files, a grader, and a README entry.
- <session-monitor> (separate local service) as the session driver: start a session
  in a folder with a fixed command, send prompts, wait for the turn to
  settle, answer dialogs, close the session. <session-monitor> already handles the
  <pane-driver> behaviours measured there: version-dependent dialog keys,
  status lag, the dialog region in the screen read, and the background
  work exit screen.
- A scratch repo per run with the plugin under test; the "no rules"
  arm loads the same repo without embo's rules.

**Flow per run.** Start session → send the seed turns one by one,
waiting for each to settle → send the probe prompt → wait → if a
dialog appears, answer it with its first option → close the session →
locate the transcript by session id → grade → append one result line.

**Grading (CLEAR-OPTIONS).** In the probe turn: pass = an
AskUserQuestion tool call; fail = the turn ends with a choice written
in prose and no AskUserQuestion call; anything else = "no choice
offered" and is reported separately, not counted as a pass.

**Output.** One JSON line per run (arm, depth, run, verdict, session
id, duration) under git-ignored `tmp/rule-bench/`, plus a summary table
of pass rate with its 95% interval per cell.

**Verification.**

| Claim | Method |
|---|---|
| The path works end to end | one manual run (task 11.2) |
| The grader is right | fixture transcripts with known verdicts (task 11.3) |
| The driver survives stalls | every <session-monitor> call has a time limit; a timed-out run is recorded as "error", never retried blindly |
| Results are repeatable | run the pilot twice; rates within the sampling spread |

**<session-monitor> HTTP API used** (from <session-monitor>'s source, reported by the <session-monitor> session
2026-11-25; not yet exercised by us — task 11.2 does that):

| Step | Request | Reply / notes |
|---|---|---|
| Sign in | `POST /api/login {password}` | cookie `atc_session` (12 h); 5 tries per 60 s |
| Start options | `GET /api/start-options` | allowed models and effort levels |
| Start | `POST /api/sessions {path, kind:"claude", model?, effort?, prompt?}` | `{paneId}`; `prompt` is one line, may be `/embo:start` |
| List | `GET /api/sessions` | rows with `paneId`, `agentSessionId` (the Claude Code session id), `status` |
| Watch | `POST /api/watch {paneId, agentSessionId}` | required before any pane route |
| Prompt | `POST /api/prompt?pane=<id> {text}` | `{stateChangeSeq}`; refuses `not_waiting` if busy, never queues |
| Read dialog | `GET /api/gate?pane=<id>` | `gated`, `options[]`, one-use `token` |
| Answer | `POST /api/gate/answer?pane=<id> {token, answer:{kind:"key",value}}` | token errors (`gate_token_*`, `gate_vanished`) mean re-read, never "done" |
| Close | `DELETE /api/session?pane=<id>&kill=1` | closes the pane |

Rules for the driver: no `Origin` header (a mismatch is refused); JSON
bodies only; a turn has settled when `stateChangeSeq` advances and the
session is waiting; re-read the dialog right before each answer.
Live setup: <session-monitor> on port 7777 from the main <session-monitor> checkout, <pane-driver> 0.9.5.

**Measured in task 11.2 (2026-11-25).**
- The transcript is `~/.claude/projects/<cwd with "/" and "." as
  "-">/<session id>.jsonl`; the driver finds it by session id.
- Status sequence for one probe: idle → working → blocked (dialog) →
  working → done; a turn ends at `idle`, `done` or `blocked`.
- Start takes up to ~40 s inside <session-monitor>; the driver allows 90 s.
- Workspace trust: an interactive session in an untrusted folder holds
  back all hooks, so <pane-driver> gets no session id and <session-monitor> closes the pane.
  Runs use a plain folder (no own `.git`) inside a trusted checkout.
- The <session-monitor> password is read from <session-monitor>'s `.env` inside the script and
  sent to the login call on stdin; it never appears in a command line
  or output.

## References

- `plugin/hooks/behavioral-reminder.sh:20-125` — detectors + injection.
- `plugin/commands/start.md` — rule + checklist source of truth.
- PRD §POC outcome — the 3-run POC result (author-primed, uncontrolled;
  see PRD open items) and the re-injection hypothesis.
- NotebookLM notebook `f7d92dcc-7e99-4a7a-b5c1-d7d379838766` — evidence.
