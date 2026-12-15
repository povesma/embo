---
description: >
  End-of-session command: make the session durable in the docs tree —
  detect decisions, findings, and progress not yet written to the docs,
  compact completed subtask evidence, and surface uncommitted work.
---

# /embo:wrapup — End-of-Session Wrap-Up

## Goal

Session idempotency — the docs tree (PRD / tech-design / tasks) reflects
everything decided, discovered, or completed this session, so the next
session resumes from the docs, not from conversation memory.

## Compaction Rule

Applied to task lists (`tasks/**/*-tasks.md`) only, never to PRDs,
tech-designs or seeds. A task list holds the current state; git holds
the history.

> Target shape, in order: (1) title and one or two lines on what the
> feature is and where its code lives, keeping the header lines
> `**Priority**`, `**Why**`, `**Blocks**` and `**Why next**` as written; (2) **Facts to keep** —
> constraints, gotchas and verified behaviour a future change must
> respect, one bullet each, lifted out of old notes before they are
> deleted; (3) **Decisions** — only those still in force, each with its
> reason in one or two lines; (4) **Done** — one line per finished story
> or group: what works now and the result; (5) **Open** — every `[ ]`
> and `[~]` item: what is left and the one fact needed to do it.
>
> Delete everything else: boilerplate sections ("Relevant Files",
> "Notes", "TDD Planning", "Estimation", "Next Steps"), instructions of
> finished work, attempt histories, superseded or struck-through items,
> private details (session IDs, private paths, names of private
> services).
>
> Safety: count open items before and after; each one removed must be
> merged into another open item or shown finished by evidence already in
> the file, and the report says which. Story headers with listed
> subtasks are not separate items. Rewrite only files git tracks; save an
> untracked file's original under `tmp/` first.
>
> Idempotent: a file already in this shape is left unchanged.

## Steps

**Progress in the statusline.** Each of Steps 1–5 opens with its own
`embo-session-state progress` call, issued as a separate Bash call before
the step's other work, so the statusline shows `embo:wrapup N/5 <step>`
while wrapup runs. Run it even when the step then finds nothing to do.
Every argument is required: the wrapper refuses a call with a missing
argument rather than guessing.

### 1. Find modified task files

```bash
embo-session-state progress ${CLAUDE_SESSION_ID} 1 5 tasks
```

```bash
git diff --name-only HEAD
```

Filter to `tasks/**/*-tasks.md`. If none, print "No task files modified
this session." and skip Step 3's compaction work (still run Step 3's progress call).

### 2. Detect untracked session information

```bash
embo-session-state progress ${CLAUDE_SESSION_ID} 2 5 untracked
```

Compare the session's decisions, findings, completed work, and the
working-tree diff against the docs tree. Flag anything with no doc home:
docs-first violations, task progress not yet reflected in status markers,
decisions or findings written nowhere, doc references (paths, tools,
tasks) in this session's touched docs that no longer resolve, and
corrections captured this session that are not yet workflow rules.

**Write each update to the doc whose rules cover it (PRD /
tech-design / tasks). Do not ask first.** Recording what the session
established is this command's purpose, not a menu: you hold the
session context and the user does not, so "which of these should be
written down?" asks them to ratify a judgment only you have the
evidence for — and the answer is almost always "all of them".

Ask — via `AskUserQuestion`, for that item only — only on genuine
doubt: the correct content is ambiguous, two docs conflict and
picking a winner is a real decision, or the update targets a file
outside the docs tree (a user's global `CLAUDE.md`, a shipped
command file). Everything else: write it.

**Save the reasons for chosen next steps.** Run `embo-next pending`.
Each line is `<task> | <source> | <reason>`: a next step chosen in this
or an earlier session that has not been saved yet. For each, in the
task list of the folder whose name starts with that task number, write
`**Why next**: <source> — <reason>` in the header (above `## Tasks`),
replacing any existing `**Why next**` line. Do not ask first. Then run
`embo-next done`. A task whose list cannot be found is named in the
Step 5 report instead.

If nothing is flagged, say so.

### 3. Compact each file

```bash
embo-session-state progress ${CLAUDE_SESSION_ID} 3 5 compact
```

For each file:
- Read it.
- Count its open items (`[ ]` and `[~]`), rewrite it into the
  compaction rule's shape, and count again.
- **Write it. Do not ask for confirmation.** The rule decides what
  goes, the open-item count guards against losing work, the change is
  in git, and the user cannot judge a line count without re-reading
  the file themselves.
- **Report it only when the saving is substantial** — at least 20%
  of the file, or at least 50 lines. Below that, write the file and
  say nothing about it: a few lines saved is not worth the user's
  reading time, and a report they must parse to conclude "that was
  nothing" costs more than the compaction gained. Time is more
  precious than tokens.

### 4. Surface uncommitted work

```bash
embo-session-state progress ${CLAUDE_SESSION_ID} 4 5 git
```

```bash
git diff --stat HEAD
```

If non-empty, list the files and ask via `AskUserQuestion`: commit now
(invoke `/embo:git commit`) or leave uncommitted.

### 5. Report

```bash
embo-session-state progress ${CLAUDE_SESSION_ID} 5 5 report
```

Prepare the report; it goes into the final message in Step 6, not
here (text between tool calls is easy to miss):

- Doc updates applied (Step 2) — the doc and what was written.
- Files compacted (Step 3) — `N lines → M lines (−K)`, open items
  before → after, and for each open item removed, where it went
  (merged into which item, or which evidence shows it done).
- Anything deferred for genuine doubt — what, and why undecided.
- Commit status (Step 4).

### 6. End the session

```bash
embo-session-state wrapup ${CLAUDE_SESSION_ID}
```

Sets this session's phase to `wrapped_up` (statusline `✓`). The literal
`${CLAUDE_SESSION_ID}` token is substituted by Claude Code before the
Bash call; the wrapper rejects an empty or unsubstituted id with a
non-zero exit (not fatal).

Then write the final message: the Step 5 report, followed by this
banner as the very end of the turn:

```
════════ SESSION WRAPPED UP ════════
Nothing more runs in this session.
Carried to the next session:
- <open item> — recorded in <doc>
To continue: run /clear (or open a new session), then /embo:start.
```

List every open item under "Carried to the next session" (write `none`
if there are none); each must already be written in the docs tree by
Step 2. **Offer no next action:** no `AskUserQuestion`, no menu, no
question, nothing after the banner. This turn is the one exception to
the "every turn closes with the next move" rule. A hook refuses
`AskUserQuestion` once the phase is `wrapped_up`, and the closing check
refuses a turn that ends without the banner.
