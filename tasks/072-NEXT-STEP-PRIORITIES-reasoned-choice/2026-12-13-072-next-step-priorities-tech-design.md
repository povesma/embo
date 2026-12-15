# 072: Choosing what to work on next, with stated reasons - Technical Design

**Status**: Approved
**PRD**: [2026-12-13-072-next-step-priorities-prd.md](2026-12-13-072-next-step-priorities-prd.md)
**Created**: 2026-12-13

## Overview

One small script, `embo-next`, ranks open tasks by a fixed rule and
records which step was chosen. `/embo:start` and `/embo:impl` show its
top options with reasons; `/embo:wrapup` writes the reasons into the
task lists. Priority, motivation and blocking are three header lines in
each task list. A coordinator is declared by one line in the project's
`CLAUDE.md`. Kept deliberately light: no new hook, no new agent.

## Current Architecture (verified on branch feat/072, from main)

- The session-scout agent (Haiku; tools Read, Grep, Glob only) globs
  `tasks/**/*-tasks.md`, ranks active files by modification time, reads
  the full body of the top file only, and returns a digest with a
  "Recommended next" block — `plugin/agents/session-scout.md:4-5, 23,
  33-35, 60`. It cannot run a command.
- `/embo:start` builds its menu from the recommended task plus "review
  critically / wrap up / tell me what to do" —
  `plugin/commands/start.md:535-536`; the choice tool holds at most 4
  options — `start.md:113`.
- `/embo:impl` asks how far to continue after each sub-task; nothing
  offers the next task when a task ends — `plugin/commands/impl.md:172`.
- `/embo:wrapup` Step 2 writes session decisions into the docs tree
  without asking; the compaction rule keeps task-list headers and
  "Decisions" — `plugin/commands/wrapup.md:26, 67, 80`.
- Project-scoped, git-ignored per-session state already exists under
  `<git-toplevel>/tmp/` (`plugin/bin/embo-task-state:17, 58`).
- Bin wrappers with a sibling `*.test.sh` fixture test are the
  established pattern (`plugin/bin/embo-task-state.test.sh`,
  `embo-profile.test.sh`).
- Past design decisions from memory: not consulted — the claude-mem
  worker returned an error on 2026-12-13.

## Proposed Design

### Task-list header fields

Three optional lines in a task list's header, written by `/embo:tasks`
and by hand:

```
**Priority**: high | medium | low
**Why**: <one line: why this task matters>
**Blocks**: <task numbers, comma-separated>
```

A fourth line is written only by `/embo:wrapup`:

```
**Why next**: <source> — <reason>
```

### Coordinator declaration

One line anywhere in the project's `CLAUDE.md`:

```
embo-coordinator-priorities: <path relative to the repo root>
```

The file it names is a JSON array, highest first:
`[{"task": "070", "reason": "<one line>"}]`. embo only reads it.

### `embo-next` (new, `plugin/bin/embo-next`)

- `rank [task-number ...]` — the arguments are the tasks the user named
  in this session. Prints one line per open task, best first:
  `<task> | <source> | <rule> | <reason>`, then any notes (coordinator
  declared but file missing or unreadable; unknown task ids; a request
  that matched no task). Order:
  1. coordinator list order (source `coordinator`);
  2. tasks named in the arguments (source `request`);
  3. `**Priority**` high > medium > low (source `task doc`, reason =
     the `**Why**` line);
  4. inferred: blocks another open task > has a `[~]` item or is the
     active task in `embo-task-state` > newest last commit of the task
     list, uncommitted counting as newest (source `inferred`).
  Ties at the end break by task number, so the order is always the same.
- `tasks` — prints the open task lists as a JSON array of
  `{task, priority, why, blocks, started}` (header fields are read only
  above the `## Tasks` heading; `archive/` paths are skipped). `rank`
  builds on it; it also lets tests check parsing directly.
- `choose <task> <source> <reason>` — appends one JSON line to
  `<git-toplevel>/tmp/embo-next/choices.jsonl`.
- `pending` — prints the recorded choices (all sessions).
- `done` — empties the file after wrap-up has written them.

Ranking is done with `jq` over a small JSON built from the header lines,
open-marker counts and one `git log` call over `tasks/`. Reasons are
printed as data, cut to one line.

### Command changes

- **start.md** — Batch A gains `embo-next rank`. The scout is given the
  top-ranked task and only names its next open subtask (it no longer
  ranks). The menu shows the top two ranked tasks, each description
  carrying source and reason, the first marked "(Recommended)" with why
  it beats the second; then "review critically" and "tell me what to
  do". The chosen task is recorded with `embo-next choose`.
- **impl.md** — when a task or story ends, run `embo-next rank`, offer
  the top options the same way, and record the choice.
- **wrapup.md** — Step 2 runs `embo-next pending`, writes or replaces
  each chosen task's `**Why next**` line, then `embo-next done`. The
  compaction rule keeps the four header lines.
- **tasks.md** — the task-list template includes the three header lines.
- **session-scout.md** — drop the ranking step; take the top task as
  input.

## Data Models

- Header lines: as above; absent lines mean "not declared".
- Coordinator file: JSON array of `{task, reason}`.
- Choice record: `{"task", "source", "reason", "session"}` per line.

## Error Handling

- Missing or malformed coordinator file: skipped, one note line; ranking
  continues with the other sources.
- Unknown task id (coordinator or request): ignored, one note line.
- No open tasks: prints nothing; the menu falls back to "tell me what to
  do".
- `embo-next` failing: the command shows the menu without ranking and
  says so; nothing blocks the session.

## Testing Strategy

`plugin/bin/embo-next.test.sh`, following the existing bin tests:
fixture `tasks/` trees in a temporary git repo, asserting the exact
`rank` output for each case below, and the `choose` / `pending` /
`done` round trip.

## Verification Approach

| Requirement | Method | Scope | Expected Evidence |
|-------------|--------|-------|-------------------|
| FR-1 precedence (incl. partial coordinator list) | `auto-test` | unit | embo-next.test.sh: precedence cases pass |
| FR-2 header fields read | `auto-test` | unit | priority, why, blocks fixtures pass |
| FR-3 coordinator line + file, missing/malformed/unknown id | `auto-test` | unit | note lines asserted |
| FR-4 inferred order, stable date | `auto-test` | unit | blocks > started > recent; same output twice |
| FR-5 repeatable ranking | `auto-test` | unit | identical output across runs and fresh clone |
| FR-6 reasons in menus | `manual-run-claude` | integration | live /embo:start menu shows source + reason per task |
| FR-7 impl end-of-task menu | `manual-run-claude` | integration | live /embo:impl task end shows ranked options |
| FR-8 choices saved at wrap-up, incl. earlier session | `manual-run-claude` | integration | `**Why next**` lines present after wrapup; git diff after start empty |

## Trade-offs

- **Script ranks, scout details** (chosen) vs scout ranks by a prose
  rule: the prose rule has already been ignored once, and the PRD
  requires a repeatable order.
- **One choices file for the project** (chosen) vs per-session state:
  one file makes "leftovers from an earlier session" automatic.
- **No enforcement hook** (chosen, per maintainer): menus following the
  ranking is checked by live runs only; a hook can be added later if
  menus drift.
- **Coordinator line in CLAUDE.md** (maintainer's choice): it is
  committed with the project; a local file under `.git/embo/` was the
  alternative.

## Files to Create/Modify

**Create**: `plugin/bin/embo-next`, `plugin/bin/embo-next.test.sh`.
**Modify**: `plugin/commands/start.md` (Batch A, menu),
`plugin/agents/session-scout.md` (drop ranking),
`plugin/commands/impl.md` (end-of-task menu),
`plugin/commands/wrapup.md` (Step 2, compaction rule),
`plugin/commands/tasks.md` (header template), README (header fields,
coordinator line), `plugin/commands/wiring.test.sh` (start calls
`embo-next rank`; wrapup calls `pending`/`done`).
**Migrate once**: the 8 seed files' free-form priority lines, into their
task lists when those exist.

## Dependencies

Internal: `embo-task-state get` (active task), `jq`, `git`. No external
libraries.

## Security Considerations

Coordinator, request and header text is used only as ordering input and
displayed reasons; it is never run or followed. Reasons are cut to one
line.

## Performance Considerations

One `git log` over `tasks/` and one pass over task-list headers per
`rank`; runs inside Batch A, so `/embo:start` gains no turn.

## Rollback Plan

Remove the `embo-next` calls from the four command files and restore the
scout's ranking step; the header lines are inert without the script.

---

**Next Steps**:
1. Review and approve design
2. Run `/embo:tasks` for task breakdown
