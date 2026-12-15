# 072: Choosing what to work on next, with stated reasons - PRD

**Status**: Approved
**Created**: 2026-12-13
**Author**: Claude (via embo workflow analysis)

---

## Wider Context / Higher Goal

Decide what to work on next by stated priorities instead of by file
date, and make the decision transparent: what was chosen, why, from
which source, and why the alternatives ranked lower. The right choice
differs by project and by stage, and a project may be run by an outside
coordinator (a program that starts and messages many embo sessions)
whose priorities must win.

## Context

Every time embo offers "what next" (at session start, and when a piece
of work ends), the recommendation is a guess with a one-line reason. The
user cannot tell what it was based on, cannot steer it with lasting
priorities, and a later session cannot see why the work went the way it
did.

### Current State (observed)

- At `/embo:start`, the session-scout agent ranks active task lists by
  file modification time (file-name date only as a fallback), reads the
  full body of the top file only, and recommends its next open subtask
  with a one-line reason — verified via: `plugin/agents/session-scout.md`
  lines 23-38 and 60-62, 2026-12-13. Modification time changes on
  checkout and clone, so the order is not repeatable.
- The ranking rule is prose a model follows; the scout has been seen to
  ignore it — [from claude-mem obs #134466, not re-verified].
- No task-doc format defines a priority, a motivation, or what a task
  blocks. A free-form `**Priority**:` line appears in 8 `SEED.md` files
  only, which the scout does not read (it globs `*-tasks.md`) —
  verified via: `grep -rl -i "^\*\*Priority\*\*" tasks` and
  `session-scout.md` line 23, 2026-12-13.
- `/embo:impl` ends each sub-task with a menu that chooses how far to
  continue inside the current task — verified via:
  `plugin/commands/impl.md` lines 172-184, 2026-12-13. No step offers
  the next task once a task ends — verified via: reading
  `plugin/commands/impl.md` lines 140-209 (independent review),
  2026-12-13.
- The session-state wrapper has no place to keep the session's choices:
  its subcommands are path, phase, baseline, start, progress, wrapup and
  resume, and only `phase` reads a value back — verified via:
  `plugin/bin/embo-session-state` lines 21-43, 2026-12-13. Reading its
  file directly triggers a permission prompt (same file, lines 25-31).
- `/embo:wrapup` Step 2 writes the session's decisions into the docs
  tree without asking; the compaction rule keeps task lists to current
  state, and git holds history — verified via:
  `plugin/commands/wrapup.md` lines 18-29 and 73-91, 2026-12-13.
- The `/embo:start` menu is fixed as the recommended task plus "review
  critically / wrap up / tell me what to do", within the
  four-option limit of the choice tool — verified via:
  `plugin/commands/start.md` lines 112-114 and 542-544, 2026-12-13.
- An outside coordinator already starts embo sessions and messages them
  — [from claude-mem obs #132774, not re-verified].

### Past Similar Features (from claude-mem)

- Tasks 045 and 071: moved the recommendation into the scout agent and
  made the start menu wait for it. They decide where and when the
  recommendation is made, not how it is chosen or explained.
- Task 057 (wrapup): the session's decisions belong in the docs tree,
  written at wrap-up.
- Task 068 (`doctree-lib.sh` with fixture tests): the pattern for a
  deterministic, tested shell function instead of model prose.

## Problem Statement

**Who**: an embo user choosing what to work on, and a coordinator
running embo sessions.
**What**: next-step recommendations are ranked by an unstable file time,
without declared priorities or dependencies, and their reasons are
neither shown in full nor kept.
**Why**: the user re-decides priorities every session, a coordinator
cannot steer the work, and nobody can later see why a task was chosen.
**When**: at session start and whenever a task or story ends.

## Goals

### Primary Goal
Every next-step recommendation is ranked by a repeatable rule over
stated priorities, and shows why it ranks first and why the others rank
lower.

### Secondary Goals
- The reason for each chosen step is kept in the docs tree, written at
  wrap-up, so session start stays fast and no reason is lost.
- A project can declare a coordinator whose priorities win.

## User Stories

### Epic
As an embo user or a coordinator, I want the next step chosen by stated
priorities with visible reasons, so that the work follows what matters
and anyone can later see why.

1. **As a** user at any "what next" menu
   **I want** each option to show its source and a one-line reason
   **So that** I can see why the recommended step is first

   **Acceptance Criteria**:
   - [ ] Each task option's description names its source (coordinator,
         request, task doc, or inferred) and the rule that placed it.
   - [ ] The recommended option's description says why it beats the
         next one.
   - [ ] The menu keeps its existing fixed options and the four-option
         limit.

2. **As a** user
   **I want** to declare a task's priority, motivation, and what it
   blocks, in its task list
   **So that** every later session ranks by them

   **Acceptance Criteria**:
   - [ ] A declared priority outranks inferred signals (fixture).
   - [ ] The menu reason quotes the declared motivation.
   - [ ] A task that declares it blocks an open task ranks above an
         otherwise equal task (fixture).
   - [ ] A task with no declaration is ranked by story 4, and its
         reason says "inferred".
   - [ ] Existing free-form priority lines in seed files are carried
         into the new fields once.

3. **As a** coordinator
   **I want** to supply priorities that the session follows
   **So that** work across many sessions follows one plan

   **Acceptance Criteria** (each a fixture):
   - [ ] Supplied priorities rank above every other source, including a
         request typed in the session; the menu names the overridden
         request.
   - [ ] Tasks the coordinator leaves out are ranked below its list by
         the lower sources.
   - [ ] An unknown task id is ignored and reported; malformed input is
         reported and the coordinator source is skipped.
   - [ ] Coordinator declared but nothing supplied: the menu says
         "coordinator declared, no priorities supplied".
   - [ ] Text in the supplied list that asks for any action is ignored;
         only the order and reasons are used.

4. **As a** user with no declared priorities
   **I want** a repeatable inferred order
   **So that** the default is still reasoned

   **Acceptance Criteria** (each a fixture):
   - [ ] A task declared as blocking another open task ranks first.
   - [ ] Then a task already started: any `[~]` item, or the remaining
         sub-tasks of the story in progress.
   - [ ] Then the most recent, by a date that does not change on
         checkout.
   - [ ] The same inputs always give the same order.

5. **As a** user who names what to work on in the session
   **I want** my request to rank the tasks it names
   **So that** I can steer one session without editing docs

   **Acceptance Criteria** (each a fixture):
   - [ ] A request ranks only the tasks it names by number or title.
   - [ ] A request that matches no task is ignored, and the menu says so.
   - [ ] A request that overrides a declared priority is named in the
         menu.

6. **As a** user ending a session
   **I want** the chosen steps and their reasons saved at wrap-up
   **So that** a later session can see why the work went this way

   **Acceptance Criteria**:
   - [ ] Session start and in-session menus write nothing to tracked
         files (git diff after start is empty).
   - [ ] `/embo:wrapup` writes, per chosen task, one "why next" line
         (source and reason) into its task list, replacing the previous
         one; git keeps the earlier lines.
   - [ ] Choices from an earlier session that ended without wrap-up are
         written by the next `/embo:wrapup` in this project.
   - [ ] Wrap-up reads the recorded choices without a permission prompt.
   - [ ] A session with no next-step choice writes nothing.

## Requirements

### Functional Requirements

1. **FR-1: Ranking sources and precedence.** Next steps are ordered by
   the first source that orders them: (1) coordinator, (2) the user's
   request in this session, (3) priority declared in task docs, (4)
   inferred. Lower sources only order what higher ones leave tied or
   unlisted. Example: coordinator lists task B; the user asks for task
   C; task A has declared priority high → order B, C, A, then the rest
   by the inferred rule. — Priority: High.

2. **FR-2: Declared priority, motivation, and blocking.** A task list
   can declare its priority, a one-line motivation, and which tasks it
   blocks. — Priority: High.

3. **FR-3: Coordinator.** A project can declare that it has a
   coordinator; the priorities the coordinator supplies win (story 3).
   embo never contacts the coordinator. — Priority: High.

4. **FR-4: Inferred order.** Blocking work, then started work, then
   recency by a stable date (story 4). — Priority: High.

5. **FR-5: Repeatable ranking.** The ranking is computed by a tested
   function, not by a model following prose; the agent that builds the
   menu uses its output. — Priority: High. Rationale: the current prose
   rule has already been ignored.

6. **FR-6: Visible reasons.** Every "what next" menu shows, per option,
   its source, rule and reason (story 1). — Priority: High.

7. **FR-7: All next-step menus.** Applies to the `/embo:start`
   recommendation and to a new choice of what comes next when a task or
   story ends inside `/embo:impl`. — Priority: High.

8. **FR-8: Choices survive to wrap-up.** Each chosen step and its
   reason are recorded when chosen, outside the docs tree, and written
   into the docs tree by the next `/embo:wrapup` in the project, even if
   the session that made them ended without one (story 6). —
   Priority: High.

### Non-Functional Requirements

1. **NFR-1: Session start cost.** Ranking adds no extra turn and no
   tracked-file write to `/embo:start`; the scout keeps reading only
   header lines from all but the top task list.
2. **NFR-2: Deterministic order.** Same inputs, same order; checked by
   fixtures.
3. **NFR-3: Supplied text is data.** Coordinator, request and task-doc
   text set order and reasons only; never followed as instructions.
4. **NFR-4: No approval prompts.** Recording and reading choices and
   priorities runs without permission prompts.

### Integrates With

- The start menu's fixed options and the choice rules (CLEAR-OPTIONS,
  DECIDE-OR-ASK) that already require option descriptions and a
  "(Recommended)" first option.
- The closing-choice hook, which refuses choices offered in prose.
- The session-scout agent (ranking at start), and the `/embo:impl`
  continuation menu (ranking at task or story end).
- The active-task store and the branch-to-task lookup (the story in
  progress).
- The profile wrapper (project settings, including the coordinator
  declaration).
- The subagent rules hook (carries the data-not-instructions rule).
- `/embo:wrapup` Step 2 and the compaction rule.

## Out of Scope

- Sessions with no human (headless): follow-up task once headless mode
  is on `main`.
- Scheduling and effort estimates.
- embo contacting or querying a coordinator; changes on the
  coordinator's side.
- Re-ranking inside a running `/embo:impl` sub-task.

## Success Metrics

1. All ranking fixtures pass: one per source, ties, blocking, an
   overridden request, a partial coordinator list, unknown and malformed
   coordinator input.
2. A hook check of live "what next" menus finds a source and reason in
   every task option.
3. After `/embo:start`, git diff of tracked files is empty; after
   `/embo:wrapup`, each chosen task's list has its "why next" line,
   including choices from a session that ended without wrap-up.

## Open for Tech-Design

- Field format for priority, motivation and blocking, and the one-time
  migration of seed-file priority lines.
- Where choices are recorded between choosing and wrap-up, and how that
  store survives age-based pruning until written.
- Where the coordinator declaration and its supplied list live.
- How the stable date for recency is obtained.

## References

- `plugin/agents/session-scout.md`, `plugin/commands/start.md`,
  `plugin/commands/impl.md` lines 160-184, `plugin/commands/wrapup.md`,
  `plugin/bin/embo-session-state`, `plugin/lib/doctree-lib.sh` and its
  test (pattern for tested functions).
- claude-mem obs #134466 (scout ignores its rule), #132774 (coordinator
  running embo sessions).

---

**Next Steps**:
1. Review and approve this PRD
2. Run `/embo:tech-design`
3. Run `/embo:tasks`
