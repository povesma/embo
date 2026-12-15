# 036: Token Efficiency in embo Task Files — Technical Design

**Status**: Draft
**Created**: 2026-07-02
**PRD**: `2026-07-02-036-TOKEN-EFFICIENCY-task-file-compaction-prd.md`

---

## Compaction Rule: current state only

A task list holds the current state; git holds the history. The rule
rewrites a list into a fixed shape instead of trimming lines.

**Why the shape, not a line filter.** The earlier rule kept or dropped
single lines under `[X]` items and never touched anything else; when
tested it took a file from 114 to 100 lines. A manual cut of 12 task
lists (2026-11-24) found most of the length elsewhere: boilerplate
sections ("Relevant Files", "Notes", "TDD Planning", "Estimation"), the
instructions of finished subtasks, superseded items kept "for history",
attempt logs, story headers repeating their subtasks, and stale `[~]`
markers. With the shape, 4,073 lines became 635 (−84%) with no open item
lost. Cost: `impl.md` grows by about 80 tokens for the write-time part.

**The rule** (copied into `/embo:wrapup`; `/embo:impl` carries the
write-time part):

> Target shape, in order: (1) title and one or two lines on what the
> feature is and where its code lives; (2) **Facts to keep** —
> constraints, gotchas and verified behaviour a future change must
> respect, one bullet each, lifted out of old notes before they are
> deleted; (3) **Decisions** — only those still in force, each with its
> reason in one or two lines; (4) **Done** — one line per finished story
> or group: what works now and the result; (5) **Open** — every `[ ]`
> and `[~]` item: what is left and the one fact needed to do it.
>
> Delete everything else: boilerplate sections, instructions of finished
> work, attempt histories, superseded or struck-through items, private
> details (session IDs, private paths, names of private services).
>
> Safety: count open items before and after; each one removed must be
> merged into another open item or shown finished by evidence already in
> the file, and the report says which. Story headers with listed
> subtasks are not separate items. Rewrite only files git tracks; save an
> untracked file's original under `tmp/` first.
>
> Idempotent: a file already in this shape is left unchanged.

---

## Components

### 1. Evidence format in `/embo:impl` (edit `plugin/commands/impl.md`)

**Current** (`impl.md:147–151`):
```
→ <summary> [live] (<date>)
→ <summary> [simulated: <reason>] (<date>)
```
No verbosity constraint. The `<summary>` field accepts arbitrary length.

**Change**: add a compact format rule immediately after the format block,
before the examples. No structural change to the format itself — just an
explicit constraint on what `<summary>` must and must not contain.

Text to insert after line 151:

```
**Compact summary rule**: `<summary>` must be one clause stating the
outcome or decision. Add a second clause only if something unexpected
occurred. Omit: how the work was done, intermediate states that were
superseded (TDD red phases, bug-found states fixed before [X] was marked),
and tool invocation details. The evidence line is a permanent record, not
a session log.

Bad:  `→ wrote tests first (TDD red: 3 failed), then implemented, then
      ran again: 3 passed, 0 failed [live] (2026-07-02)`
Good: `→ 3 passed, 0 failed [live] (2026-07-02)`

Bad:  `→ found a naming conflict in foo.py, renamed to bar.py, re-ran,
      now all pass [live] (2026-07-02)`
Good: `→ renamed foo→bar (naming conflict); 5 passed, 0 failed [live]
      (2026-07-02)`
```

### 2. Selective reading in `/embo:start` (edit `plugin/commands/start.md`)

**Current** (`start.md:439–441`): Glob `tasks/**/*-tasks.md`, read all
surviving files in full, unconditionally.

**Change**: replace the unconditional read instruction with a two-path read.

**Completeness heuristic**: count `[X]` markers vs total `[ ]` + `[~]` + `[X]`
markers in the file. If ≥80% are `[X]`, the file is "mostly complete."

**Implementation in the command text**: the model counts markers by scanning
the file content after reading it. This is a judgment instruction, not a
grep — the command text instructs the model to read each file and then decide
whether to use the full content or extract only the open items.

Revised instruction (replaces lines 439–441):

```
- Tasks: use the **Glob tool** with pattern `tasks/**/*-tasks.md`. Discard
  matches whose path contains `/archive/`. For each surviving file:
  - Read it.
  - Count `[X]` markers vs all task markers (`[ ]`, `[~]`, `[X]`).
  - If ≥80% are `[X]` (mostly complete): use only the file's header block
    (title, status line, story titles) and lines containing `[ ]` or `[~]`.
    Discard completed subtask bodies and their evidence notes from context.
  - Otherwise: use the full file content.
  - When the user selects this task for active work, re-read the full file.
```

**Why not grep/awk**: `start.md` already forbids `find`, loops, and `$(...)`.
The model reads the file and applies judgment — consistent with the existing
pattern. No new tool permissions needed.

### 3. `/embo:wrapup` — new command (`plugin/commands/wrapup.md`)

**Trigger**: user runs `/embo:wrapup` at end of session.

**Goal**: session idempotency — the docs tree (PRD / tech-design / tasks)
reflects everything decided, discovered, or completed this session, so
the next session resumes from the docs, not from conversation memory.

**Steps** (in order):

1. **Identify task files touched this session**
   Use `git diff --name-only HEAD` to find modified files, filter to
   `tasks/**/*-tasks.md`. If none, report "no task files modified this
   session" and skip step 3 (compaction).

2. **Detect untracked session information**
   Compare the session's work (decisions, findings, completed work, and
   the working-tree diff) against the docs tree. Flag:
   - docs-first violations — changes made with no covering doc;
   - task progress the task files do not yet reflect;
   - decisions or findings with no home in PRD / tech-design / tasks;
   - doc references (paths, tools, tasks) that no longer resolve;
   - corrections captured this session that are not yet workflow rules.
   For each flag, propose an update to the doc type whose rules cover
   that information; apply only on confirmation.

3. **Compact each modified task file**
   For each file:
   - Read it.
   - Count open items, rewrite the file into the compaction rule's shape,
     count again. Every open item stays, is merged into another, or is
     shown done by evidence already in the file.
   - Write without asking (the change is in git); report "N lines → M
     lines", open items before → after, and where each removed one went.

4. **Surface uncommitted work**
   Run `git diff --stat HEAD`. If non-empty, list the modified files and
   ask: commit now, skip, or note it for next session.

5. **Optional session observation**
   Ask: "Save a session summary to claude-mem? (y/n)". If yes, prompt for
   a one-line summary and save via `mcp__plugin_claude-mem_mcp-search__observation_add`
   (or `memory_add` on the worker runtime — verify tool name in impl).

**Safety constraints** (non-negotiable):
- Never compact `[ ]` or `[~]` subtasks — only `[X]`.
- Never write without showing the diff summary and receiving confirmation.
- Compaction never touches PRD, tech-design, seed, or other non-tasks
  files; step 2 may update any doc in the tree, but only as a proposal
  the user confirmed.
- Idempotent: an immediate second run flags nothing and writes nothing.
- If `git diff` is not available, skip step 1 and ask the user which task
  files to compact.

### 4. `plugin.json` update

**Current** (`plugin/.claude-plugin/plugin.json:1–19`): no `commands` field —
plugin.json contains only metadata (name, version, description, author,
homepage, repository, license, keywords). Command discovery is file-based
(Claude Code scans `commands/`), not declared in plugin.json.

**Constraint verified**: no plugin.json edit is needed to register a new
command. Adding `plugin/commands/wrapup.md` is sufficient. A version bump
IS required to trigger `/plugin update` for existing installs.

**Version bump**: `0.1.2` → `0.1.3` when this ships.

### 5. Bounded task ingestion in `/embo:init` (edit `plugin/commands/init.md`)

**Was**: Step 4d read every file under `tasks/` in full as the
claude-mem write path (the observer captures reads); main-context cost
grew linearly with the archive and overflowed on large trees.

**Shipped (0.2.9)**: Step 4d ("Catalogue the tasks directory") collects
name-only type counts via Glob and recent folder names via `ls -t`; the
printed summary block is the claude-mem baseline. session-scout scans
newest-first and stops when the remaining, older files can no longer
change the resumption recommendation — cost bounded by decision
relevance, not archive size. Bulk semantic import of a large archive is
out of session scope (a future claude-mem batch pipeline).

---

## Rejected Alternatives

**Automatic compaction on `[X]` mark in /embo:impl (write compact, never
verbose)**: rejected. During active development, verbose evidence is useful
— the developer may be mid-session and the extra detail aids debugging.
Compaction at session end (wrapup) captures the same result without
interfering with active work.

**A separate `/embo:compact` command (compaction only, no wrapup)**: rejected
in favour of `/embo:wrapup`. A broader end-of-session command is more useful
and is the natural trigger. Compaction-only is too narrow to stand alone.

**grep-based marker counting in /embo:start**: rejected. `start.md` forbids
`find`, loops, `$(...)`. A model judgment call after reading the file is
consistent with the existing pattern and needs no new permissions.

---

## Files Changed

| File | Change |
|---|---|
| `plugin/commands/impl.md` | Add compact summary rule after evidence format block (lines ~151–152) |
| `plugin/commands/start.md` | Replace unconditional task-file read with completeness-gated two-path read (lines ~439–441) |
| `plugin/commands/wrapup.md` | New file |
| `plugin/.claude-plugin/plugin.json` | Version bump `0.1.2` → `0.1.3` |

README command table update (add `/embo:wrapup`) is a docs-only change,
not a functional one — included in the same commit.

---

## Verification Plan

| Item | Method |
|---|---|
| Compact summary rule in impl | `[verify: code-only]` — text change only; verified by reading the updated section |
| Selective reading in start | `[verify: manual-run-claude]` — run `/embo:start` on a session with a ≥80%-complete task file; confirm startup summary omits completed subtask bodies |
| `/embo:wrapup` detection step | `[verify: manual-run-claude]` — run after a session with untracked progress (a completed subtask not yet marked) and an undocumented change; confirm both are flagged and updates applied only after confirmation |
| `/embo:wrapup` compaction step | `[verify: manual-run-claude]` — run on a task file with known verbose evidence; confirm diff summary shown, compacted file written after confirmation |
| `/embo:wrapup` uncommitted work step | `[verify: manual-run-claude]` — run with a dirty working tree; confirm modified files listed |
| Version bump | `[verify: code-only]` |
