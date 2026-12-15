# 033: Bundle Test Subagents into the Plugin — Seed

**Status**: Not started (seed only; run /dev:prd to begin)
**Origin**: split out of task 032 (plugin packaging), 2026-06-18
**Priority**: medium — `/embo:impl`'s test steps are incomplete for
plugin users until this lands.

## Problem

The 5 test subagents (`test-backend`, `test-review`,
`test-e2e-planner`, `test-e2e-generator`, `test-e2e-healer`) are
documented in CLAUDE.md but are not on `main`. Task 032 ships the embo
plugin without them (deferred by decision), so `/embo:impl`'s testing
workflow does not work out-of-box for plugin users.

They ARE in this repo's history: commit 627b015 added them as
`.claude/agents/test-*.md`, and the branch `feature/005-fix-save-memory`
(tip a981365, also on origin) holds the latest versions, with the
removed save_memory calls. `feature/002-test-subagents` is fully inside
it. Keep that branch until this task has copied the files.

## Scope (validate in PRD/tech-design)

- Copy the 5 `test-*.md` from `feature/005-fix-save-memory` (a981365)
  into `plugin/agents/`; compare with the maintainer's
  `~/.claude/agents/` copies and take the newer text.
- Preserve upstream/license attribution: per CLAUDE.md, the three e2e
  agents are forks of `microsoft/playwright` — keep their attribution
  intact.
- Rewrite any `/dev:` references inside them to `/embo:` (consistent
  with 032's namespace flatten).

## Related

- Task 032 (plugin packaging) — FR-7 deferred here.
- CLAUDE.md "Test Subagents" section describes the canonical roles.
