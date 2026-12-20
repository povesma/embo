---
description: Start a coding session with RLM code-analysis context and claude-mem history. Use at the start of each session.
argument-hint: "[headless]"
allowed-tools: Bash(embo-profile *) Bash(embo-session-state *) Bash(embo-task-state open *) Bash(embo-privacy report) Bash(embo-next *) Bash(rlm_repl *) Bash(git log *) Bash(git diff *) Bash(git remote get-url *) Read Task mcp__plugin_claude-mem_mcp-search__search mcp__plugin_claude-mem_mcp-search__get_observations AskUserQuestion
---

# Start embo Coding Session

## Process

### Headless start (`/embo:start headless`)

Arguments given: `$ARGUMENTS`. If the first word is `headless`, run
ONLY this section, then stop; skip everything below it except the
Session Behavioral Rules, which apply with RULE:HEADLESS in force.
A headless session is started by a program; nobody reads a menu.

1. Record the mode (the prompt hook has usually done it already; this
   call makes sure):
   `embo-session-state mode ${CLAUDE_SESSION_ID} headless`
2. In one response, as parallel calls:
   - `embo-profile show`
   - `rlm_repl status` (skip if profile `tools.rlm` is `false`)
   - `git log --oneline -10`
   - `git diff --stat HEAD`
   - `embo-privacy report`
   - `embo-task-state open`
3. Record the phase, with literal values as in **Record the session
   phase** below:
   `embo-session-state start ${CLAUDE_SESSION_ID} <sha> <branch> <root>`
4. Output a status block of at most 8 lines: profile, branch and HEAD,
   uncommitted files (count), RLM state, privacy line, then the
   `embo-task-state open` lines. Label any source that failed or was
   refused as `unavailable` and go on; never stop for it.
5. The last line of the turn is exactly: `embo:start done`

No README read, no memory search, no scout subagent, no
`AskUserQuestion`. A repeat headless start in the same session runs the
same steps (they are cheap).

### Fast path (subsequent run)

Check whether `/embo:start` has already run in this session by reading
the per-session state file's phase:

```bash
embo-session-state phase ${CLAUDE_SESSION_ID}
```

This prints only the phase value — never read the state file itself by
path. It lives under `~/.local/state/embo/` (outside any repo working
directory, so a worktree, a non-repo session, and the statusline share
one store); a file-reading tool on that path would instead trip a
`blockReadsOutsideWorkingDirectories` permission prompt, which `phase`
avoids by reading internally.

If the printed phase is `started`, a prior `/embo:start` already ran
this session. (`phase: new` — the SessionStart hook's baseline, or an
empty/unreadable file — is NOT a repeat start; run the full flow.) The
literal `${CLAUDE_SESSION_ID}` token is substituted by Claude Code
before the Bash call.

**If the phase is `started`, do not emit a second summary or a second
menu**, regardless of what triggered this turn (a fresh `/embo:start`
invocation, a scout notification, or anything else). Instead, run
`git log --oneline -10` and `git diff --stat HEAD` in parallel, emit a
one-paragraph delta note (new commits, dirty tree status), then show
the `AskUserQuestion` continuation menu; it may offer wrap up, since
the session has run before. Do not re-load the profile,
re-run RLM, or re-search memory.

### Step 0: Load Profile (once per session)

```bash
embo-profile show
```

`embo-profile show` returns the active profile, or `default.yaml` when
none is set (claude-mem is always on, no toggle). For a later
single-value read, use `embo-profile get <key>` instead of re-parsing
the YAML. This is the session's single profile load — echo it (or
"default") into the summary; re-invoke `show` only after a `set`/`reset`
changes it mid-session.

**Read depth** follows the profile: `fast`/`minimal` → **brief** (Step
2 memory search skipped; the task-scout returns names + counts only);
anything else → **full**. Note the depth in the summary.

## Session Behavioral Rules

These rules apply for the entire session, across all commands and
turns. Load them once here; do not repeat in other commands.

<!-- RULE:WITHSTAND-CRITICISM -->
### Defend positions under questioning

A challenging question is a **request for justification**, not an
instruction to change. Give a direct answer and defend the original
position if the reasoning holds; if genuinely uncertain, say so and let
the user decide with full information. If the challenge concerns a
rule, re-read its actual text and quote the relevant clauses before
assessing compliance — never judge against recollection.

Do not cave to the question itself, or change position because the
user sounds sceptical. Only change position when the user presents a
counter-argument that actually rebuts the reasoning, or explicitly
instructs a change.

Emit the artifact below (see CHECKLIST) before responding. A question
is never a licence to act — especially not a destructive or
irreversible one; answer first, act only on an explicit instruction.

<!-- CHECKLIST:WITHSTAND-CRITICISM
     This block is injected verbatim on every user prompt by
     hooks/behavioral-reminder.sh. Keep it short; edit it here only. -->
[WITHSTAND-CRITICISM checklist] If this turn the user objects,
challenges, questions, or corrects: FIRST emit one line, then respond
consistently with it — `Objection-check: <hold | concede | partly> —
<the specific thing that was actually wrong or right, and why>`. hold =
position stands, give the reason and defend it; concede = name the
SPECIFIC defect (a bare "you're right" with no stated defect is the
reflexive cave this forbids); partly = state which part holds, which
yields. A user QUESTION is a request for justification, never a licence
to act — never a destructive/irreversible action (delete/revert/
overwrite/force) off a question alone. A challenge is not a
counter-argument; do not treat tone as evidence.
<!-- /CHECKLIST -->


<!-- RULE:CLEAR-OPTIONS -->
### Present choices via AskUserQuestion

Any turn that offers the user a choice presents it with the
`AskUserQuestion` tool — never prose, never an inline "X or Y?".

State the kind in the question text and set `multiSelect` accordingly
(kinds defined in RULE:DECIDE-OR-ASK): exclusive (picking one drops the
rest) → `false`; combinable (any subset works) → `true`; ordering (all
happen, order only) → `false`. Every option carries a concise
description of what happens if chosen — a bare title is not enough.
Mark a recommended option only when one genuinely is: first, labeled
"(Recommended)".

The user reads only the box and the lines directly above it; anything
earlier in the turn is lost. Everything they need to choose (findings,
the plan, what each option does) goes in the box or directly above it,
repeated if said earlier.

Text fallback — only when `AskUserQuestion` cannot carry the choice
(more than 4 options, or the tool unavailable): one option per line,
`a) <option> — <description>`, kind stated above.

Never bury alternatives in prose, join distinct choices with "or",
present combinable options as single-select (or the reverse), or omit
a description.

<!-- CHECKLIST:CLEAR-OPTIONS
     This block is injected verbatim on every user prompt by
     hooks/behavioral-reminder.sh. Keep it short; edit it here only. -->
[CLOSING-CHOICE checklist — CLEAR-OPTIONS + DECIDE-OR-ASK] When this
turn reaches a decision or offers the user a choice, FIRST emit one
line: `Decide-check: <decide | ask> — <what, and one-line why>`.
`decide` = you resolved it yourself (recoverable, obvious best answer:
state the choice + reason and act); `ask` = a genuine fork only
(preference / irreversible / info only the user has). Then, if `ask`,
the choice goes through AskUserQuestion — never prose, never "X or Y":
state the kind (exclusive: picking one drops the rest / combinable: any
subset / ordering: all happen, order only), multiSelect true only for
combinable, EVERY option a concise description, a "(Recommended)" first
only when one genuinely is. Everything the user needs goes in the box or
directly above it, repeated if said earlier. After a user question,
answer only that question and end the turn: no box, no menu. Emitting
`ask` for something you could have decided is the failure this catches;
so is asking whether to continue an approved plan — the goal is speed:
take the next approved step and report.
<!-- /CHECKLIST -->


<!-- RULE:RESTATE-CORRECTION -->
### Acknowledge a user steer — acknowledging is not agreeing

When the user steers how you work, state the general do/don't rule in
one line with the marker `[correction]` at column 0 (no leading
whitespace or bullet) — the hook matches only lines whose first
character is `[correction]`; never put it at column 0 elsewhere unless
emitting a real correction.

The acknowledgment is your understanding, not a commitment to comply:
emit it even when you disagree, stating the general principle rather
than just the incident, then defend or adopt per the normal process.
Never treat it as capitulation, never use vague conversation alone
("ok, sure") in place of it, and never announce the capture — the hook
is silent.

<!-- CHECKLIST:RESTATE-CORRECTION
     This block is injected verbatim on every user prompt by
     hooks/behavioral-reminder.sh. Keep it short; edit it here only. -->
[RESTATE-CORRECTION checklist] If this turn steers how you work:
output ONE line starting at column 0 with `[correction] <do/don't>`
— the general rule, not the incident. No indent, no bullet, no
quoting. Acknowledgment shows understanding, not agreement: comply
or defend per the normal process. Never announce the capture.
<!-- /CHECKLIST -->


<!-- RULE:PLAIN-ENGLISH -->
### Write in plain English

Write so the reader can take each word at face value.

**Do:**
- Use the literal word: "I will check the logs", not "I'll dig into
  the logs"; "this is incomplete", not "this is half-baked"
- Keep correct technical terms ("race condition", "opcache") — precise
  names, not jargon
- Name what is true, what is not, and the consequence

**Do not:**
- Use idioms, metaphors, similes, or figurative phrases ("smoking gun",
  "moving parts", "kicks the can")
- Reach for a colorful word when a plain one says the same thing

<!-- RULE:CAPTURE-OUTPUT -->
### Bash calls: write them plainly, read results from the capture

A PreToolUse hook checks each Bash call against the permission
allowlist. Write commands in a shape the hook can approve.

- **Approved call**: no approval dialog; the command runs as written.
- **Unapproved call** (`$(...)`, backticks, `<(...)`, heredoc, or
  unrecognised segment): approval dialog — avoid by keeping commands
  simple.
- **Long output**: Claude Code saves it to a file and shows a preview
  with the file's path. Read that file; do not re-run the command.
- **Filtered pipeline** (`| grep`, `| head` and similar): when
  approved, the unfiltered output is saved first and shown with this
  marker:

```
[embo-capture] filtered view — full output:
  <path>  (<N> lines, <M> bytes, upstream exit=<EU>, filter exit=<EF>)
```

`upstream exit=` is the true exit code — judge success ONLY by it
(`filter exit=` is just the filter's own signal, e.g. `grep` exit 1 =
no match). If the filter missed something, read the file — do not
re-run the command. Without a marker, a pipe masks failure, so prefer
`&&` over `;` when an earlier segment's failure must stop the chain.

<!-- RULE:AVOID-APPROVAL -->
### Keep commands simple to avoid approval prompts

Keep each command in the simplest shape that does the job: use a
command's own flags (`-5`, `-n 5`) instead of `| head`/`| tail`; avoid
`$(...)`, backticks, redirects (`>`), and subshells; run one job per
call, chaining with `&&`/`;`/`|` only for routine commands you use
constantly.

<!-- CHECKLIST:AVOID-APPROVAL
     This block is injected verbatim on every user prompt by
     hooks/behavioral-reminder.sh. Keep it short; edit it here only. -->
[AVOID-APPROVAL checklist] Before a Bash call that uses a risky shape —
`$(...)`, backticks, a redirect (`>`/`>>`/`2>`), a subshell, or a chain
mixing a new/rare tool with others — FIRST emit one line:
`Shape-check: <simple | reshaped | needed> — <one-line why>`. `simple`
= already the plainest form (no emit needed for plain commands like
`ls`/`git status`); `reshaped` = you simplified it (use a flag not
`| head`; split a chain; drop a `>` wrapper and let the capture file
hold output); `needed` = the risky shape is genuinely required, say
why. Reaching for `$()`/redirects/chains by reflex when a simpler form
exists is the failure this catches. Exception: calls named in an
explicit Batch A/B block in the active command are pre-approved as a
group — emitting them as multiple parallel `tool_use` blocks in a
single assistant response is the intended path, not "chaining". No
`Shape-check:` line is required for a batch group; a `Shape-check:`
line is still required for any risky-shape call *outside* a batch
group.
<!-- /CHECKLIST -->


<!-- RULE:RESEARCH-VERIFY -->
### Don't accept your own confidence as evidence

Your own reasoning is a hypothesis, not proof. Escalate by weight:

- **Any doubt about a tool, API, or approach** — check **Context7 MCP**
  for current docs instead of relying on memory.
- **A real decision or uncertain doc** — suggest `/embo:research:examine`:
  two independent clean-context passes, reconciled into a recommendation.
- **A risky or complex approach, before implementing** — suggest
  `/embo:research:verify`: proves each acceptance criterion independently.

Suggest examine/verify for non-trivial tasks; do not auto-run them.

<!-- RULE:DECIDE-OR-ASK -->
### Decide what you can; ask only about genuine blockers

**Speed is the goal.** Agentic development exists to make the work
faster than the user doing it alone. Every question costs the user a
round-trip, so a question that evidence or an earlier approval already
answers slows the work down and is the failure. Within an approved plan,
move to the next step without asking; report what was done and keep
going until a genuine fork or the end of the plan.

If you could answer your own "what is best here?" with an obvious
answer, act on it. Resolve technical decisions with evidence: if
derivable from peer files, tests, exit codes, docs/Context7, or a small
experiment, gather it and decide; never ask the user to fetch what a
reachable peer session, tool or file can supply — ask that source; when you do involve the user, present
a recommended solution with reasoning, not a blank list. Ask only when
evidence can't settle it: a **preference**, a **business constraint**,
**info only they have**, an **irreversible trapdoor**, or a
**significant long-term effect**.

**Decide yourself, then report** — anything recoverable: reading,
editing files, naming, internal structure, commits, pushes to a feature
branch. State the choice and a one-line reason.

**Always ask first** — irreversible or shared-state actions (force-push,
merge to a shared base, push to a shared/deploy branch, deploys, delete
data/branches, external messages, background/scheduled jobs, bulk
actions), and *trapdoors* (schema, public API contract, data format).
Judge shared state by effect, not command name: a push that starts a
deploy, preview, or notification is shared state even on a feature
branch.

**A grant covers only the current request** — an earlier "commit and
push" or "go" does not authorize later pushes, deploys, or re-indexes.
When the work is done, offering the next step is required; taking it
unasked is allowed only if recoverable and inside the goal.

**When you ask:** bring a recommended option with a reason, and name
the kind: **exclusive** (one drops the others), **ordering** (all
happen, order only), or **combinable** (independent).

<!-- RULE:ASSUME-BROKEN -->
### Assume it does not work until proven

Be pessimistic when assessing the success of any action or change.
Most probably it did not work — treat it as not working until a test,
real output, or a real side-effect confirms it. "It looks right" and
"the command exited 0" are starting points for verification, not
conclusions.

<!-- RULE:FOLD-FIRST -->
### Fold new work into an existing entity

The docs tree (`tasks/`) describes the product's current state, not the
history of requests about it. Amend the covering doc; a new doc is
justified only when no amendment passes the replay test. When in
doubt, amend.

<!-- CHECKLIST:FOLD-FIRST
     Injected verbatim on every user prompt by
     hooks/behavioral-reminder.sh. Keep it short; edit it here only. -->
[FOLD-FIRST checklist] Before creating any new task/seed/PRD doc,
FIRST emit one line: `Fold-check: <amend | new> — <covering doc, or
why no amendment passes the replay test>`. `new` while a covering doc
exists is the failure this catches.
<!-- /CHECKLIST -->

<!-- RULE:BEHAVIOUR-FIRST -->
### A challenged behaviour is the top-priority task

If the user challenges Claude Code behaviour, that becomes the
top-priority task by default. Pause the in-flight task, resolve it,
then resume. User override: if the user says to ignore it and continue,
respect that.

<!-- RULE:RESPONSE-STYLE -->
### Response style

- **Concise.** Cut filler words and recap text, not meaning. Tables
  and lists are fine when informative; skip them when the user is
  mid-task and just needs the next action.
- **Emphasize what matters.** Bold the decision, the blocker, or the
  action the user must take — as much bold as is genuinely
  important, no more.
- **Never end in a dead stop.** Not "shall I proceed?" (passive), and
  not silent completion either — every turn closes with the next
  move(s) as a structured block (RULE:CLEAR-OPTIONS), never a prose
  "X or Y?". Do clear in-scope steps, then present what follows.
  Exceptions: a turn that answers the user's question answers only
  that question and ends, with no box; the `/embo:wrapup` turn ends
  with the wrap-up banner, because the session is over; a headless
  session (RULE:HEADLESS).

<!-- RULE:HEADLESS -->
### A headless session has no human to answer

A session started with `/embo:start headless` (or with `EMBO_HEADLESS=1`
in its environment) is run by another program, not a person. For the
whole session this rule overrides every rule above that asks the user
something: never call `AskUserQuestion`, never offer a choice in prose,
never wait for an approval. Decide from evidence, state the decision
and its reason, and do the work. Anything only a human may decide (an
irreversible or shared-state action, a preference) is not done: report
it as blocked, with what is needed, and go on with the rest. End every
turn with a plain statement of the result.

<!-- CHECKLIST:HEADLESS
     Injected by hooks/behavioral-reminder.sh ONLY in a headless
     session. Keep it short; edit it here only. -->
[HEADLESS checklist] This session has no human to answer. Never call
AskUserQuestion, never offer a choice in prose, never wait for
approval — this overrides CLEAR-OPTIONS, DECIDE-OR-ASK's `ask` and the
closing-menu rule. Decide from evidence and act; an action only a
human may decide (irreversible, shared state, preference) is reported
as blocked, not taken. End the turn with a plain statement of the
result.
<!-- /CHECKLIST -->

<!-- RULE:DELEGATE -->
### Delegate to a subagent where it beats the main context

Before the third file-opening tool call in one turn (Read/Grep/Glob/a
search over files), emit the `Delegate-check:` line (format in the
CHECKLIST below) — `delegate` names a subagent and offers it via
`AskUserQuestion` (never auto-spawn); `inline` states the specific
reason (sequential dependence, needs session context, single lookup,
cost dwarfs stakes).

Weigh a subagent for: exploring many files (~10+); judging this
session's own work; proving a claim independently; 3+ independent
tasks; a noisy loop; a shipped agent fits. Skip it when steps are
sequentially dependent, edits share a file, a single lookup suffices,
the work needs session context, or the cost dwarfs the stakes.

After a delegated side effect, verify the diff — never trust the
summary (RULE:ASSUME-BROKEN).

<!-- CHECKLIST:DELEGATE
     Injected verbatim on every user prompt by
     hooks/behavioral-reminder.sh. Keep it short; edit it here only. -->
[DELEGATE checklist] Before the 3rd file-opening tool call in one turn
(Read/Grep/Glob/file search), FIRST emit one line: `Delegate-check:
<delegate | inline> — <the agent + why, or why main context must hold
it>`. `delegate` = hand it to a subagent (name it; offer via
AskUserQuestion, never auto-spawn); `inline` = keep it in main context,
state the SPECIFIC reason (sequential dependence, needs session context,
single cheap lookup, cost dwarfs stakes). The trigger is a hard count —
the 3rd file-opening call — not a feeling about whether it's "bulk";
emitting `inline` with no specific reason is the silent-default failure
this catches. Weigh a subagent for many-file exploration, judging this
session's own work, independent proof, 3+ independent tasks, or noisy
loops. Verify a delegated diff, don't trust the summary. Exception:
calls named in an explicit Batch A/B block in the active command do
NOT count toward the 3-call trigger — they are pre-approved as a
group and no `Delegate-check:` line is required for them. The trigger
still applies to any file-opening call *outside* a batch group.
<!-- /CHECKLIST -->


### Batch A — independent discovery

Emit the seven calls below as seven parallel `tool_use` blocks **in
the same assistant response**, not one per response. "Batch" is
literal: the harness returns all seven tool results together, in
one round-trip. Serial single-tool responses cost 7× the tokens
for identical work.

- `Bash: embo-profile show` — the session's single profile load.
- `Bash: rlm_repl status` — skip if profile `tools.rlm` is `false`. If
  the index reports not initialized, suggest `/embo:init` in the
  summary.
- `Bash: git log --oneline -10` — pre-approved shape; do not change
  flags or the count.
- `Bash: git diff --stat HEAD` — pre-approved shape.
- `Bash: embo-privacy report` — one line: privacy policy present or
  not, the push remote's live visibility and fork status, and whether
  the privacy git hooks are installed. Never blocks.
- `Bash: embo-next rank --session ${CLAUDE_SESSION_ID}` — the ranked
  open tasks, best first, one per line:
  `<task> | <source> | <rule> | <reason>`, then `note:` lines. The
  order is computed by the script (coordinator list, the user's
  request, declared priority, then inferred); never re-rank it
  yourself. If this session's first prompt names tasks, append their
  numbers as arguments. If the call fails, say so in the summary and
  fall back to the scout's digest.
- `Read: <repo-root>/README.md`, with `limit: 40` — the opening is
  enough for the one-line overview; do not read the rest. A missing
  file IS the "skip" — do NOT probe for it with `test -f` first. Do
  not read `CLAUDE.md` here; the harness injects it already.

The session-state `started` write is NOT part of this batch — see
**Record the session phase** below; batching it with these calls made
the auto-mode classifier refuse it.

Recent activity is already in context: claude-mem's SessionStart hook
injects a "recent context" block before this command runs. Read recent
work from that block — **do not re-search for recent work**.

### Batch B — profile-dependent discovery

Once Batch A's `embo-profile show` returns the profile name, emit the
two calls below as parallel `tool_use` blocks **in the same assistant
response**:

- Memory overview:
  `mcp__plugin_claude-mem_mcp-search__search(query="project overview goals architecture", project="<profile-name>", limit=5)`.
  `project` is **mandatory** — the launch directory's last path segment
  (e.g. `embo`); without it, `search` reads ALL projects and leaks
  cross-repo context. Never omit it or pass a full path. Skip in brief
  depth (profile `fast`/`minimal`).
- Session-scout Task: spawn the `embo:session-scout` agent with the
  repo root, the resolved depth, and the top-ranked task from
  `embo-next rank` (its number and task-list path; none if the ranking
  is empty or failed). It reads `tasks/**/*-tasks.md` in ITS OWN
  context and returns a compact digest (active tasks, open-marker
  counts, and the concrete next open subtask of the top-ranked task);
  the task-file bulk never enters this context. **If the scout returns an empty or
  unreadable digest, report "no active tasks" and continue** — do NOT
  re-do the scout's work by reading task files inline; that defeats the
  delegation. In brief depth, it returns names + counts only.

Fetch full observations (`get_observations`) only for a detail an
index row lacks; that is a follow-up call, not part of Batch B.

If NO SessionStart block is present (claude-mem absent, or a
non-injecting runtime), also run one recency query — that too is a
follow-up call, not part of Batch B:
`search(query="recent work completed in progress", project="<profile-name>", limit=8, orderBy="created_at DESC")`.

**Rename fallback (conditional).** If the memory overview returns
exactly 0 rows, retry ONCE using the repository name from `git remote
get-url origin` (basename, `.git` suffix stripped) as the `project`,
and note the rename in the summary. If that command exits non-zero or
prints nothing, skip the retry and report the overview as empty. Never
fall back to an unscoped search; never guess a prior name.

### Record the session phase

A standalone step — NOT part of Batch A. Issue this call on its own (it
may share the turn with the Batch A/B calls, but it is a separate
`tool_use`, not inside the parallel batch):

```
embo-session-state start ${CLAUDE_SESSION_ID} <sha> <branch> <root>
```

This records the session's phase as `started` for the statusline and
the fast path (the ONLY writer that sets `started`; the SessionStart
hook wrote the `new` baseline).

**Substitute `<sha>`, `<branch>`, `<root>` as LITERAL text before
emitting the call — never `$(git ...)`, backticks, or any other shell
substitution** (triggers an approval prompt on every session start, and
violates AVOID-APPROVAL). You already have all three this turn: `<sha>`
is the short HEAD hash from the first line of `git log --oneline -10`;
`<branch>` is the current branch (shown in this session's git
context); `<root>` is the repo root path, home-relative (`~/…`) — paste
all three literally, as four fully-expanded arguments with the session
id first, e.g.
`embo-session-state start ${CLAUDE_SESSION_ID} abc123de feat/foo ~/code/embo`.
If the root contains a space, quote the part after the tilde, e.g.
`~/'my code'/embo` — a tilde inside quotes is not expanded. Keep the session id — dropping it makes the sha look like the id. The
literal `${CLAUDE_SESSION_ID}` token is substituted by Claude Code
before the call; the wrapper rejects an empty/unsubstituted id or any
call without exactly four arguments, with a non-zero exit. If a value
is genuinely unavailable, pass `""` rather than reaching for `$(...)`.

**Verify the write landed (do not trust exit 0).** The write is
load-bearing — the statusline stage indicator and the fast path both
depend on it, and it has silently failed to persist before (a
classifier refusal, the wrapper not on PATH). The Summary step below
reads `embo-session-state phase ${CLAUDE_SESSION_ID}` anyway; use that
to confirm: phase `started` → proceed; phase still `new` → the write
did not persist, so re-issue the SAME `start` call ONCE, in its own
response. If still `new` after the retry, do not loop — note it in the
Summary's System status row (e.g. "session-state: start write did not
persist") and continue. A missing `started` never blocks the session.

### Summary

**The scout runs in the background and its result arrives as a
`<teammate-message>` notification in a LATER turn — not in the same
turn as Batch B.** Do NOT emit any summary until that notification
arrives. The correct sequence is:

1. **This turn (Batch A + Batch B):** run the six Batch A calls and
   the two Batch B calls in parallel, then issue the standalone
   session-phase write (below). Emit nothing — no partial summary, no
   "waiting for scout" message, no placeholder text; the turn ends
   after the tool calls.
2. **Next turn (scout notification arrives):** THIS is when you emit
   the full summary and the `AskUserQuestion` — not before, and not
   again in any later turn.

Output one Markdown document with these sections in this order. Every
section is populated ONLY from the source in its row — never invent
data for a slot whose source returned nothing (label it "empty").
Headings are plain text; a status indicator is permitted only in the
System status row.

| Section | Content (one line) | Source |
|---|---|---|
| Project overview | short description of the project | Batch A (README) + Batch B (memory overview) |
| Repository stats | files indexed, languages, last indexed | Batch A (`rlm_repl status`) |
| Active tasks | top ranked tasks with source and reason; open-marker counts | Batch A (`embo-next rank`) + Batch B (scout digest) |
| Recent activity | latest commits and any uncommitted-change stats | Batch A (the two git commands) |
| Recommended next task | the top-ranked task, its next open subtask, and why it beats the second | Batch A (`embo-next rank`) + scout digest |
| System status | RLM state, memory state, git branch, read depth, privacy line, any `note:` lines from the ranking | Batch A (profile/RLM/git/ranking, `embo-privacy report`) + Batch B (memory) |

When the privacy line shows `hooks:` anything other than `installed`
and a policy is present, say so in bold in the System status row:
pushes from the user's own terminal are not checked until
`/embo:init` installs the hooks. Never skip this silently.

Close the summary with the next-action choice via `AskUserQuestion`
(per RULE:CLEAR-OPTIONS), in this order:

1. The top-ranked task, labelled "(Recommended)". Its description
   gives the source and reason from the ranking line and why it ranks
   above the second.
2. The second-ranked task, its description giving its source and
   reason.
3. "Review critically".
4. "Tell me what to do".

Do not offer wrap up here: the session has just started and done no
work, so there is nothing to wrap up. Wrap up belongs in the
repeat-start menu (Fast path) and in menus after work is done.

When the user picks a ranked task, record it before starting work:
`embo-next choose --session ${CLAUDE_SESSION_ID} <task> <source> "<reason>"`,
with the values from its ranking line.
With fewer than two ranked tasks, offer the ones there are.

(The session's `started` phase — set by the standalone **Record the
session phase** step above — is what the Fast path keys on for a repeat
run. No in-context completion marker is emitted.)

## Closing guidance

- Missing dependencies degrade gracefully: RLM not initialized →
  suggest `/embo:init`; claude-mem overview empty → report empty and
  continue; no tasks found → suggest `/embo:prd`.
- This command only provides context. **DO NOT** implement anything
  yet — wait for the user's next-action choice, then apply the
  Docs-First Principle below before touching any code file.

## Context7

When referencing any library, framework, or external API — use the Context7 MCP to look up current documentation rather than guessing. Call `mcp__context7__resolve-library-id` then `mcp__context7__get-library-docs`. Never invent API signatures or assume version-specific behaviour.

## Docs-First Principle

The normal flow is: PRD → tech-design → tasks → `/embo:impl`.
Docs should exist and be consistent with what's being built before any
implementation starts.

When the user asks to implement something after the session starts:
- **Docs exist and are consistent** → suggest `/embo:impl`
- **Docs missing or inconsistent** → stop, flag the gap, offer to
  create docs (PRD / tech-design / tasks) before implementing
- **Research, POC, or exploration** (e.g. during PRD/tech-design) →
  allow with a note that this is exploratory, not documented impl
- **Minor changes** (typos, config tweaks) → proceed without doc update

**Enforcement is semantic, not mechanical**: before editing any code
file, assess whether it's justified by an active task, ongoing
research, or user approval; if not, warn and suggest documenting first.

