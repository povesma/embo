# 036: Token Efficiency in embo Task Files — PRD

**Status**: Draft
**Created**: 2026-07-02

*This PRD was compacted to ~100 lines as a demonstration of the rule it defines.*

---

## Problem

`/embo:impl` appends verification evidence to each subtask as it completes.
No compaction step exists. Over a multi-session feature a task file accumulates
process narration, superseded intermediate states, and live-test transcripts —
none of which are needed after the subtask closes.

`/embo:start` reads all active task files in full on every startup, loading
that noise into the startup context window each session.

**Measured signal**: manual compaction of one completed task file reduced it from
516 to 107 lines (79%) without losing any decision-relevant content. A ~4:1
noise-to-signal ratio in a completed task file is structural, not incidental.

**Core deliverable**: the compaction rule is NOT yet defined. The candidate
rule that emerged must be validated against real task files before being encoded
into any command:

> Retain a line if and only if it states a decision, a constraint, an unexpected
> finding, or a verification result (what ran + outcome). Discard if the line
> describes the process by which something was done, or narrates a superseded
> intermediate state.

---

## Scope

Seven delivery pieces, in dependency order:

**1. Validate the compaction rule** (blocks everything else)
- Apply the candidate rule to 3–5 completed task files via a subagent pass
  (examine-advisor or equivalent)
- Present retain/discard decisions for human review; resolve ambiguous cases
- Output: a plain-English rule, ≤6 lines, ready to paste into a command file

**2. Compact evidence at write time in `/embo:impl`**
- Enforce the validated rule when marking `[X]`: one decision/outcome clause +
  one deviation clause (only if present) + one evidence line
- Process narration and superseded intermediate states are explicitly forbidden
- No extra tool calls or steps — format constraint only

**3. `/embo:wrapup` — new end-of-session command**
- Goal: session idempotency — no important session information is lost.
  Everything decided, discovered, or completed during the session ends up
  in the respective docs tree (PRD / tech-design / tasks), each per its
  own rules, so the next session resumes from the docs, not from
  conversation memory
- Detects violations of the docs-first principle and work not timely
  tracked in the docs (including task progress the task files do not yet
  reflect), doc references that no longer resolve, and session
  corrections that should become workflow rules; proposes the
  corresponding doc updates
- Idempotent itself: running wrapup twice in a row changes nothing on
  the second run
- Steps: compact task files touched this session; surface uncommitted work
  and work that has not landed; optionally save a session observation to
  claude-mem
- "Not landed" — PROPOSED by the root-cause review, not yet approved by
  the owner (raised after 86 commits, including a whole release, sat off
  `main` unnoticed across many sessions): for every worktree of the
  repo, commits ahead of `origin/<integration base>`, commits not pushed
  to their upstream, branches with no upstream, and untracked files.
  Compare only against `origin/…` refs, never local `main`, and say "as
  of last fetch" instead of fetching. Warn only; one line per worktree.
  The proposal also prints the same counts at session start and in
  `/embo:worktree list`.
- Safety: never changes docs silently — shows every proposed removal or
  update and asks for confirmation, OR applies the compaction rule only to
  content it classifies as unambiguous noise
- Reads only files modified since session start, not all task files

**4. Selective reading in `/embo:start`**
- For task files where ≥80% of subtasks are `[X]`: read only the status header
  and open `[ ]` items
- For files below that threshold: read in full as today
- When a user selects a task for active work: load the full file then

Items 5 and 6 are listed after the constraints below.

**7. Task lists hold only the current state**
- A task list shows what is true now: facts to keep, one line per
  finished story under Done, and the open items. No finished history,
  no replaced plans, no process narration.
- `/embo:impl` writes this shape when it marks work done; `/embo:wrapup`
  compacts the files touched in the session into it.

---

## Constraints (verified)

- Evidence format source: `plugin/commands/impl.md:147–160` — current format
  allows arbitrary summary length, no verbosity constraint
- Start reads unconditionally: `plugin/commands/start.md:439–441` — Glob
  `tasks/**/*-tasks.md`, reads all surviving files in full
- No wrapup command exists: confirmed via `ls plugin/commands/`, 2026-07-02
- New command requires entry in `plugin/.claude-plugin/plugin.json` + version
  bump — exact format to verify in tech-design
- Start's Glob + Read pattern must stay pre-approved (no `find`, no `$(...)`)

**5. Fix broken RLM exec calls in `/embo:impl`**
- `plugin/commands/impl.md` Steps 3a and 3c call `find_files_by_pattern`,
  `find_symbol`, `write_file_chunks`, and `get_related_files` — none of
  which exist in `rlm_repl.py`'s exec namespace (verified: `_make_helpers`
  at `plugin/rlm_scripts/rlm_repl.py:850` exposes only `peek`, `grep`,
  `chunk_indices`, `write_chunks`).
- These were copied from an aspirational template at day one and have never
  worked. Every call fails with `NameError`; the model falls through to
  direct `Read` calls.
- Fix: implement the missing helpers in `_make_helpers` using the
  `repo_index` already injected into the exec env at line 1119.

**6. Bounded task ingestion in `/embo:init`**
- Init catalogues the tasks tree by name (type counts, recent folders)
  and reads no task-doc content, so initialization cost stays constant
  in archive size
- Task content enters a context later, per selected task, via the
  workflow commands; the session-scout scan is bounded by decision
  relevance (stop when older files cannot change the recommendation)

## Out of Scope

- Compacting PRDs, tech-designs, seeds
- Archiving or deleting task files
- Automatic compaction without user interaction

## Success Metrics

- ≥70% token reduction at startup for task files ≥80% complete
- Zero cases in the validation set where a discarded line is later identified
  as decision-relevant

---

**Next**: `/embo:tech-design` — runs the subagent validation pass on real task
files to nail down the compaction rule before any command file is edited.
