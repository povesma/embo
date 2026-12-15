# 020-STATUSLINE-MEM-FRESHNESS — Task List

PRD and tech-design in this folder. The `mem:` segment of the status
line shows how long ago claude-mem saved its last observation.

## Facts to keep

- States: `mem:<N>m` green (≤ 10 min), yellow (≤ 30), red (older);
  `mem:idle` yellow (no observations); `mem:DOWN` red (worker
  unreachable or malformed reply); `mem:NOCURL` red (no `curl`).
- Future timestamps count as 0 minutes.
- Any edit to `cmem_segment` must re-run
  `tests/statusline/cmem_segment.test.sh` (19 cases).

## Done (2026-05-14)

- [X] 1.0 `cmem_segment` in the status line script, placed between
  `ctx %` and the time. → live render showed `mem:0m` in place
- [X] 2.0 Test matrix for all states with a mocked `curl`. → 19 passed
- [X] 3.0 README describes the states.

## Open

- [ ] 4.0 Live checks not yet run by hand; each state is covered by the
  test matrix. [verify: manual-run-user]
  - [ ] 4.1 Worker stopped → `mem:DOWN`.
  - [ ] 4.2 Worker up with an empty database → `mem:idle`.
  - [ ] 4.3 No `curl` on PATH → `mem:NOCURL`, other segments intact.
  - [ ] 4.4 `install.ps1` copies the script on Windows.
- [ ] 5.0 The test fails in a fresh clone or a worktree: it reads the
  untracked dogfood copy `.claude/statusline.sh` ("not found", exit 2).
  Point it at the shipped `plugin/statusline.sh`. [verify: auto-test]
