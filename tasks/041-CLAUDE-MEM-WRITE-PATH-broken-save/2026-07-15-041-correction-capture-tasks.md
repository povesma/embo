# Correction Capture — Task List

**Priority**: high
**Why**: `/embo:improve` is silently non-functional

PRD, tech-design and `FINDINGS-correction-capture.md` in this folder.
Code: `plugin/commands/{enable,disable}-corrections.md`, `improve.md`,
`plugin/claude-mem/` (lib, jq transform, tests),
`plugin/hooks/capture-correction.sh`.

## Facts to keep

- The mode change relies on undocumented claude-mem internals: enable
  rebuilds `~/.claude-mem/modes/code-embo.json` from the installed
  `code.json` every time, warns when the claude-mem version differs from
  the verified one, and checks the worker log for `Mode loaded:
  code-embo`. A supported mode-extension API was requested upstream and
  closed as not planned.
- Disable removes `CLAUDE_MEM_MODES_DIR` only if enable wrote it and the
  value is unchanged, and deletes the enable-record last, so a crashed
  run can be re-run.
- `/embo:improve` reads corrections with SQL on `claude-mem.db`
  (`type='correction'`), because the search tool's type filter is broken
  for custom types (upstream issue #3279) and free-text search can miss
  rows.
- The `[correction]` marker must start at column 0, in the rule and in
  the hook's pattern; unanchored, prose mentioning it matched 42 times
  per real one.
- A note typed into a rejected tool dialog is in the transcript as a
  `tool_result` with `is_error: true`; the hook records it as
  `rejection_unacknowledged` when no marker follows before the next
  prompt.
- A mode file built before the 10.0 fix lists 10 types under a heading
  that says 9; it is corrected only when `/embo:enable-corrections` runs
  again and rebuilds it.
- `.claude/corrections.jsonl` and `.claude/correction-curation.json` are
  git-ignored.

## Done (2026-07-16 to 08-16)

- [X] 1.0 `/embo:enable-corrections`: consent, version check, mode file,
  env var, worker restart, log check. → live: `Mode loaded: code-embo`
- [X] 2.0 `/embo:disable-corrections`: full undo. → live round trip
  restored the prior mode and settings
- [X] 3.0 `/embo:improve` finds corrections and remembers what was
  reviewed. → live: a curated item does not come back
- [X] 4.0 Test for the jq mode transform (fixture and installed file).
- [X] 5.0 Docs and ignore rules.
- [X] 6.0 Upstream issues filed or found.
- [X] 7.0 RESTATE-CORRECTION rule, injected every turn, makes a spoken
  correction visible to the observer. → live: captured as a correction
- [X] 8.0 Marker capture to `.claude/corrections.jsonl`, independent of
  claude-mem. → live: 4 of 4 real markers, no false positives
- [X] 9.0 Rejection-dialog notes captured as a fallback (43 assertions).
- [X] 10.0 The mode transform raises the type count in the guidance by
  one whatever it is (claude-mem 15.9.0 ships 9 types, not 6); a failing
  installed-file check prints the guidance text it could not match.
  → 15 passed, 0 failed against installed 15.9.0; corrections-lib 59
  passed [live] (2026-12-15)

## Open

- [ ] 11.0 Extension in the PRD (planned, not started): a short
  complaint that names a rule is saved, with the reply it reacts to.
