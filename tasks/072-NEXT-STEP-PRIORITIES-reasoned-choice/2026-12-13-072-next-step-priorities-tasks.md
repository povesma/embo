# 072 next-step-priorities - Task List

Every "what next" menu is ordered by `plugin/bin/embo-next` (tests:
`plugin/bin/embo-next.test.sh`), used by `plugin/commands/start.md`,
`impl.md` and `wrapup.md`; wiring checks in
`plugin/commands/wiring.test.sh`. PRD and tech-design in this folder.

**Why next**: inferred — work in progress; uncommitted changes

## Facts to keep
- In this repo 16 of 23 open task lists have a `[~]` item, so "already
  started" separates few tasks; declared priority and `**Blocks**` carry
  most of the ranking.
- `embo-next` output line: `<task> | <source> | <rule> | <reason>`, then
  `note:` lines; reasons are cut to one line and `|` is replaced.
- Command and agent files must not mention task numbers or `tasks/`
  paths (repo CLAUDE.md rule).
- 072 (`cebd144`) is merged into `dogfood/0.4-integration` (`9c0f9be`,
  local, not pushed), which the installed plugin reads; wiring 33 and
  embo-next 54 tests pass there. Conflicts in `CLAUDE.md`, `start.md`
  and `wiring.test.sh` were resolved by keeping both sides: Batch A has
  the privacy line and the ranking (seven calls).

## Decisions
- Ranking is a tested script, not a prose rule for the scout: the scout
  ignored its own recency rule before, and it cannot run commands.
- No hook enforcing menu order: the maintainer judged it too heavy;
  add one later only if menus drift.
- Coordinator declared by a line in the project's `CLAUDE.md`
  (maintainer's choice); embo only reads its JSON list.
- 041's seed priority "medium-high" carried as high: its seed says
  `/embo:improve` is silently non-functional.

## Done
- 1.0 `embo-next tasks` and `embo-next rank [--session <id>] [task ...]`:
  coordinator > request > declared priority > inferred (blocks,
  started/active, latest commit) > task number, with reasons and `note:`
  lines → 43 tests passed; on this repo `rank 70 999` puts 070 first
  and notes 999 [live] (2026-12-13)
- 2.0 `choose` / `pending` / `done` keep picks in git-ignored
  `tmp/embo-next/choices.jsonl` across sessions → 54 passed; live round
  trip on this repo [live] (2026-12-13)
- 3.1, 3.3, 3.4, 4.1, 5.1 wiring tests written (red before, green
  after); scout no longer ranks → wiring 26, embo-next 54,
  behavioral-reminder 30, closing-check 37, subagent-rules 27 passed
  [live] (2026-12-13)
- 6.0 `/embo:tasks` template has `**Priority**` / `**Why**` /
  `**Blocks**`; README section, `Bash(embo-next *)` in
  docs/REFERENCE.md, `embo-next` in CLAUDE.md; 041 now ranks first with
  its reason; seeds without a task list (030, 033, 050, 052, 054, 055,
  056) keep their priority in `SEED.md` [live] (2026-12-13)
- 3.2, 7.1 `/embo:start` in a fresh session with the merged plugin:
  ranking ran in Batch A, menu offered 041 (task doc, priority high)
  then 072 (inferred, started) with source and reason; the pick of 072
  shows in `embo-next pending`; `git status --short` empty afterwards
  [live] (2026-12-15)
- 7.2 Story end in `/embo:impl` (041 story 10.0): the continuation menu
  carried the top-ranked other task (072, inferred, started) with its
  reason; the pick shows in `embo-next pending` [live] (2026-12-15)

## Open
- [~] 4.2 `impl.md`: top-ranked other task offered at story end, top
  two at task end, pick recorded — story-end half proven by 7.2; the
  task-end menu (no open sub-task left) has not been seen live
  [verify: auto-test]
- [~] 5.2 `wrapup.md`: Step 2 writes `**Why next**` from
  `embo-next pending`, then `embo-next done` — proven by the wrap-up of
  2026-12-15 (three picks of 072 from two session ids gave one line in
  the header above; `pending` empty afterwards). Not yet seen live:
  compaction keeping the header lines, and picks of two different tasks
  from two sessions both being written [verify: manual-run-claude]
