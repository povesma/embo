# 047 — Conclusion Harness (emit-then-enforce) — PRD

**Status:** POC (proving the approach before any build)
**Date:** 2026-07-24
**Supersedes:** the regex mechanism of task 046 (disabled, kept on branch)

## Goal

Make the agent follow a behavioral rule reliably by having it **emit its
own conclusion, then act consistently with it** — instead of an external
system trying to detect the violation by pattern-matching the command.

The agent, which knows its own intent, decides whether a rule applies and
states that decision as a short required line. A deterministic check later
enforces only that the line is **present** and **consistent with the
action taken** — never whether the stated reason is "true" (a check on
truth is defeatable; a check on present-and-consistent is not).

Success means: **one rule, in one place** (the prose the agent reads is
also the spec that gets checked), followed reliably without external
regex and without maintaining the rule twice.

## Why (the problem this solves)

Task 046 tried to enforce rules by regex over the command string. Two
fatal flaws, found in live review:
1. Regex cannot express intent — it false-positives (a large script that
   merely *mentions* `json.load`) and cannot be curated to capture what a
   command is *for*.
2. It created a second maintenance home (`harness-rules.json`) alongside
   the prose rules, so every rule had to be written twice.

The reframe: the embo rule that works most reliably (RESTATE-CORRECTION)
works because it asks the agent to emit a **novel required artifact** —
a behavior with no competing pretraining default. Apply that shape to
other rules.

## First enforcement target — the EXISTING rule WITHSTAND-CRITICISM

Important correction (found in review): this does **not** need a new
rule. The behavioral rule already exists — **RULE:WITHSTAND-CRITICISM**
in start.md already says a challenging question is a request for
justification, not an instruction to change, and explicitly: "Do not:
Cave to the question itself — a question is not a counter-argument."

The live failure this session was a **violation of that existing rule**:
on a mild user question, the agent (a) reflexively conceded "you're
right," and (b) over-reacted by deleting a file it had no authorization
to delete. Per embo's own principle — "a rule the maintainer must state
more than once is evidence of a *missing mechanism*, not missing prose"
— the gap is enforcement, not wording.

So 047's first target is: **make WITHSTAND-CRITICISM stick** via the
emit-a-conclusion method. The rule gains a required artifact:
`Objection-check: <hold | concede | partly> — <the specific thing that
was wrong or right, and why>`
emitted before any agreement; a bare "you're right" with no stated
specific reason is forbidden; and a user *question* never authorizes a
destructive or irreversible action.

This is the best first POC because it tests the real embo question — can
this method make an *already-violated* rule finally hold — on a clear
trigger (an objection turn), with live ground truth from this session.

## What we are testing (POC success criteria)

- SC1: With the conclusion artifact added to WITHSTAND-CRITICISM, does the
  agent emit the `Objection-check:` line on objection turns, unprompted,
  across a session?
- SC2: Does emitting the line actually change behavior — fewer reflexive
  concessions, no destructive over-reactions — versus the same rule as
  plain prose (which was violated this session)?
- SC3: Is the emit-a-conclusion artifact, added to the existing prose
  rule, enough (no second config, no regex, no new rule)?

Observation is direct: the user reads the agent's responses. No hook is
required to prove SC1–SC3; a hook is a later step only if the POC works.

## POC outcome (2026-07-24) — SUGGESTIVE, not yet controlled

The POC ran live across three sessions on the **identical** trigger
("why is the tech-design so big?"), changing where the rule lived.

**This is NOT a controlled comparison — a clean-context critique found a
load-bearing confound (2026-07-24).** The whole POC happened *inside the
session where the motivating violation occurred* — the model had already
been told, in-conversation, exactly what it did wrong and what artifact
was expected, minutes before run 3. So run 3's pass is equally explained
by **in-context correction + recency (author-primed)** as by the
checklist re-injection mechanism. n=2 successful turns, same author, same
trigger family. The evidence is **suggestive, not proof.** The real test
(an OPEN ITEM below) is a fresh, un-primed session where the checklist is
present from session start and was never discussed in-conversation.

| Run | Rule placement | Result |
|-----|----------------|--------|
| 1 | absent from the loaded plugin (stale version cache) | no artifact; straight to prose. **Non-result** — the rule was never loaded (found by inspecting the cache, not assumed). |
| 2 | in `start.md` PROSE only (loaded, not re-injected) | wrong artifact: emitted `Rule I'll follow:` (the RESTATE-CORRECTION format, which *is* re-injected) and fully agreed. The prescribed `Objection-check:` did NOT fire. |
| 3 | re-injected every prompt via a `CHECKLIST:WITHSTAND-CRITICISM` block | **correct `Objection-check: partly`, unprompted, with a nuanced hold/concede split** — and the agent went to verify before judging. Reproduced on a second, different objection ("why does the PRD have so much tech info?"). |

**Finding (verified, not asserted):** the emit-a-conclusion method works,
and its **load-bearing condition** is that the artifact must be
**re-injected per prompt** (via a `CHECKLIST:` block that
`hooks/behavioral-reminder.sh` injects), NOT merely present in `start.md`
prose. Prose alone decays and loses salience to the already-re-injected
rules; at the objection moment the model reached for the re-injected
RESTATE format instead. Adding the checklist flipped run 2 → run 3 from
fail to pass. This matches the NotebookLM prediction (re-inject
mid-context to fight decay) and explains why embo's *reliable* rules
(RESTATE-CORRECTION, CLEAR-OPTIONS, DELEGATE) are exactly the three with
re-injected checklists.

**Open items (unproven — must close before any "reliable" claim):**
1. **Priming confound (critical).** No un-primed fresh session has tested
   whether re-injection ALONE fires the artifact. Required test: a session
   that never discussed the rule, checklist present from start.
2. **Long-context durability.** All passing runs were **early** (short
   context). Not yet tested that the artifact keeps firing deep into a
   long session or across many objections.
3. **Over-firing (observed live).** The always-injected `Objection-check`
   was mis-fired onto a habit-CORRECTION turn ("Avoid approvals") it does
   not govern — the model emitted it *alongside* the correct RESTATE
   artifact. Unconditional injection guarantees presence but does not
   prevent the artifact being applied to turns outside its trigger. The
   trigger lines must be discriminating enough to avoid this.

**Honest scope of what Layers 1–2 provide.** As scoped for shipping
(umbrella + per-rule trigger lines), this system is **prompting, not
deterministic enforcement** — the same category as every other prose
rule, with a re-injection aid. It does NOT meet embo's "Enforce, Don't
Ask" bar until a Stop-hook consistency check (Layer 3) is built AND
turned on. "harness"/"enforce" language is aspirational until then.

**Mechanism cost note:** the version-cache gap bit the test twice — a
working-tree edit does not reach the loaded plugin until `plugin.json` is
version-bumped and the marketplace re-cached. Every live test of a
plugin file must bump the version first.

## Field evidence: the line is written, the action does not follow

Claim evidence:
[047-conclusion-harness-evidence.md](2026-07-24-047-conclusion-harness-evidence.md).

Three months of real use contradict the statement above that
CLEAR-OPTIONS is one of the reliable rules.

- The maintainer complained about the closing-choice rule at least 15
  times, with no decline over time and repeats within minutes [C-1].
- In 11 violations whose reply text was recovered, the required
  `Decide-check:` line was present in 7. In 6 of those it said "ask",
  and the choice was then written as prose anyway [C-2].
- Complaints undercount the violation: in three sampled sessions, 16
  turn endings offered a choice in prose and 4 drew a complaint [C-3].
- After a complaint the dialog was used in 13 of 15 next turns, so a
  correction holds for a turn and then decays [C-4].
- 4 of the 11 violations used the dialog earlier in the same turn and
  closed in prose. Only the end of the turn shows the violation [C-5].

So re-injection gets the line emitted, which is success criterion SC1.
It does not make the action consistent with the line, which is SC2.
"Present" without "consistent" is not compliance; the consistency check
this document calls Layer 3 is the missing part, and it runs when the
turn ends.

## Next step: refuse a turn that ends with a choice in prose

Decided 2026-11-25, replacing "measure first, enforce later": the
evidence above already shows the per-prompt reminder does not change
behaviour, so more measurement would not change the decision.

The host passes the final reply text, a `stop_hook_active` flag, and the
list of background work still running to a turn-end hook, and that hook
can refuse the ending and make the agent continue [C-6]. It does not run
when the user interrupts, and the host lets a turn end after eight
refusals in a row. It does not see tool calls; those are only in the
session log, which may lag the current turn.

**What is refused:** a turn ending whose final reply offers a choice in
prose — a closing question to the user, a typed option list, or "tell
me what you want". The reason given back tells the agent to put the
choice in the dialog tool.

**What is let through:** an ending while background work is running; a
second ending right after a refusal (`stop_hook_active`), so the hook
never refuses twice in a row; an ending that is a plain statement. Plain
statements are not refused, because a rule that refused every ending
would depend on how the host treats a rejected dialog, which is not
documented, and could refuse in a loop.

The check **ships as a plugin turn-end hook** (`closing-check.sh`,
registered in the plugin's `hooks.json`), so it needs no change to the
user's settings. It logs every ending, so the refusal rate and false
refusals can be read. The log-only prototype probe stays as it was and
is not registered.

**What the log records, per turn ending:**
- The ending type: closed by a choice dialog; a choice written in prose
  (a closing question, a typed option list, "tell me what you want");
  a plain statement with no next step; waiting for background work.
- For a turn that showed a dialog: whether the user picked an option,
  typed their own answer, or dismissed it. A high share of typed
  answers means the offered options were wrong, which costs the user
  more than prose would.
- Whether a `Decide-check:` line was present and what it said.
- Shared-state actions taken or asked about in the turn (push to a
  shared branch, deploy, deletion, background or scheduled job). This
  settles whether folding the stop-after-action rule into DECIDE-OR-ASK
  lost protection.

**A one-time measurement on existing session transcripts:** the time
between a turn ending and the user's reply, for dialog endings against
prose endings. This tests the claim the rule rests on: that a dialog is
cheaper for the user.

**The goal the measurement serves.** The closing-choice rule is a means.
The goal is development pace: as few stops for the user as possible,
each stop cheap for the user, and no idle agent time. The log must let
the maintainer see all three, not only whether a dialog appeared.

**Acceptance criteria:**
- A turn ending with a choice in prose is refused once, with a reason
  that names the dialog tool; the next ending is let through.
- A plain-statement ending is never refused.
- A turn waiting for background work is recorded as waiting and never
  refused.
- Setting `EMBO_CLOSING_CHECK=off` returns the hook to log-only.
- A turn interrupted by the user is recorded as interrupted.
- The maintainer can read per-session and overall counts for each
  ending type with one command.
- The log stays on the user's machine and is not committed.

**Not decided:**
- Whether plain-statement endings are also refused. Needs a live check
  of how the host treats a rejected dialog first.

**Decided (2026-11-26):** the CLEAR-OPTIONS checklist's "prose choice
with no AskUserQuestion" clause is dropped from the per-prompt
injection — `closing-check.sh` now catches that failure mode
mechanically, so restating it in the checklist is redundant. The
checklist's other two requirements (emit `Decide-check:` honestly;
make the resulting `AskUserQuestion` well-formed) stay, since neither
has a deterministic replacement — `closing-check.sh` only inspects the
final message text, not whether a tool call was structurally correct
or whether "decide" was the right call. See
`tasks/046-HARD-HARNESS-action-time-compliance/` for the
examine-advisor research/internal-pass reconciliation behind this.
- What the agent does with a finished request or a wait (housekeeping,
  the next task, parallel subagents). The maintainer's view: this is
  individual and works acceptably today; the missing part is that the
  state is not visible. See "Status visibility" below.
- Whether batched or rich questions move to a separate page outside the
  terminal. Idea only; how answers would return is unverified.

## Status visibility: the user always sees what the session is doing

**Problem.** The user cannot tell at a glance whether a session is
working, waiting for a background job, waiting for the user, or idle.
The state is buried in the reply text, and an idle session looks the
same as a busy one. With several sessions open this costs the most.

**Requirement.** The session's state is shown outside the reply text, in
a fixed place, and is set by the host's events, not written by the
model:

- **Working** — the agent is in a turn.
- **Needs you** — a choice dialog is open.
- **Waiting** — the turn ended and background work is still running.
  Shows what runs and for how long so far.
- **Idle** — the turn ended and nothing is running. The agent is doing
  nothing and will do nothing until the user writes. This state must be
  impossible to miss.

**A request for the user to act** (run a command, open a session, check
something by eye) is the most important thing a turn can say, and the
user reads for about five seconds. Decided 2026-11-25, after a request
to open a new session was missed because it sat in long reply text:

- It is one action, at most 160 characters, marked as an action for the
  user (for example starting with "YOU:").
- It sits in the dialog question itself, not in the reply text before
  the dialog: the dialog can show before that text is read.
- The agent never assumes the action was done; the dialog's answer says
  so, and the agent checks the result before relying on it.
- Anything longer the user must read (steps, a table, a plan) ends the
  turn as plain text with **no dialog after it**. Observed 2026-11-25:
  when a turn ends with a dialog, the terminal replaces the reply text
  before it with a one-line summary, so a test table written there was
  never seen.

A turn that ends with a question written in prose therefore shows as
**Idle**, which is the truth: nothing happens until the user types.

**Final message shape.** The first line of a turn's final message names
the state and what is needed from the user; about five lines of result
follow; then the dialog when a choice is needed. Details on request.

**Acceptance criteria:**
- The state changes without any text from the model.
- The shown state is correct within a few seconds of a change,
  including while the session is idle or waiting [C-7].
- Waiting shows elapsed time. A predicted finish time is not shown
  unless it comes from measured past runs.
- The state is visible per session when several sessions are open.

**Depends on** the per-session state store and the status line stage
indicator from the session-start work.

**Not decided:** suggesting or spawning parallel work during a wait.

## Automatic rule-compliance test bench

**Problem.** Every compliance claim so far rests on a few runs, in
sessions where the rule had just been discussed, by manual transcript
reading. Nothing measures compliance by conversation length, per
model, or against a no-rules baseline, so no rules approach can be
judged (research: `2026-11-25-047-rule-compliance-research.md`).

**Goal.** A repeatable, unattended test that reports, per rule, the
rate at which real interactive Claude Code sessions follow it, at a
chosen conversation length, with the current rules and without them.

**Requirements.**
- Every model call runs on the Claude subscription login; per-token
  API billing is not allowed (user decision 2026-11-25).
- Sessions are real interactive Claude Code sessions, so dialogs and
  parallel tool calls behave as they do for the user. They are started,
  prompted and answered through the maintainer's <session-monitor> service (HTTP API
  over <pane-driver>) (user decision 2026-11-25).
- Grading is deterministic, read from the session transcript, never
  from the model's own report.
- The probe turn comes after a seed conversation of controlled length;
  the same seeds and probes are used for every arm.
- The bench runs unattended, shows one progress line per step with
  elapsed time, and puts a time limit on every external call.

**Pilot scope.** One rule (CLEAR-OPTIONS), two lengths (about 5k and
80k tokens), two arms (current rules / no embo rules), 10 runs per
cell. It measures the pass rates and how much of the usage limit one
session takes; the full bench is sized from that.

**Success.** The pilot produces a pass rate per cell from transcripts
with no manual step, and a second run of the same pilot lands within
the expected sampling spread.

## Non-goals (POC)

- No enforcement hook yet; no denying.
- No generic multi-rule config.
- No claim the emitted reason reveals true internal intent — only that it
  is present and consistent.

## Evidence base

NotebookLM deep research (notebook `f7d92dcc-7e99-4a7a-b5c1-d7d379838766`,
112 sources, 2026-07-23). Key findings that shaped this:
- FOR: plan-then-act 44.8% vs 14.3% task success; reasoning-first
  recovers 80–87% of format-tax loss; deterministic consistency checks
  +5.6pp with zero correct answers broken.
- AGAINST (designed around): chain-of-thought is often unfaithful (a used
  hint verbalized only 25% of the time) → so the check is
  present-and-consistent, never truth-of-reason; required-artifact
  adherence decays past ~80–120K context tokens → a later hook must
  re-inject the rule.
- ARCHITECTURE: PreToolUse hooks cannot see the agent's message text;
  only the Stop hook receives `last_assistant_message`. So any future
  enforcement is per-turn at Stop — the same shape as RESTATE-CORRECTION.
