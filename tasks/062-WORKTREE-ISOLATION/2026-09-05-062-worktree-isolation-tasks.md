# worktree-isolation (v1) - Task List

PRD, tech-design and test plan in this folder. Worktrees of one repo
share the RLM index and claude-mem memory; `/embo:worktree`
(`plugin/commands/worktree.md`) opens, lists and removes them through
Claude Code's own `EnterWorktree` / `ExitWorktree` tools.

## Facts to keep

- The main tree's root is the parent of
  `git rev-parse --path-format=absolute --git-common-dir`.
  `--show-toplevel` returns the worktree's own root and is wrong here.
  A worktree is detected when `--git-dir` and `--git-common-dir`
  differ (compare both in absolute form).
- `rlm_repl.py` resolves its state file to the main tree from inside a
  worktree; `--state` overrides; a bare repo or no git falls back to the
  current directory. The main tree keeps its old path.
- All index writes go through one non-blocking `fcntl` lock inside
  `_save_state`; a busy lock exits 2 with "index busy". Without `fcntl`
  (Windows) the lock is skipped with one warning.
- A lock test must hold the lock in a background process before the
  second writer starts; a sequential test passes without proving
  anything.
- `capture-correction.sh` writes corrections to the main tree's
  `.claude/`, so removing a worktree loses none.
- `.worktrees/` and `.claude/worktrees/` (where `EnterWorktree` puts
  them) are git-ignored.
- `ExitWorktree` acts only on a worktree the same session entered and
  does nothing elsewhere; its force option is `discard_changes: true`,
  which the command must never use.
- A native worktree branches from the remote default branch unless
  `worktree.baseRef: "head"` is set; the setting took effect without a
  restart.
- No-force, no `-D` and no-nesting are now rules the agent follows, not
  a script's exit code; task 067 plans a hook to enforce them.
- The worktree tools are deferred tools (listed by name, schema loaded
  on demand). The tool gate loads `EnterWorktree` first and refuses only
  if that load fails; "not in the list" does not mean absent.
- `claude --worktree feat/x` named the folder `feat+x` (slash → `+`),
  while `/embo:worktree` uses slash → `-`. Observed, not documented.

## Decisions

- **Shell wrappers replaced by one command.** The first version shipped
  `embo-worktree-start` / `-remove` scripts calling `git worktree`
  directly. They created worktrees the host could not see, and the PRD
  said not to rebuild the native lifecycle; comparable projects all
  wrap the native tools. Scripts and their tests were deleted.
- **No merge step.** An automatic finish-and-merge script was built and
  cut: worktree work merges through the normal PR flow.

## Done (2026-09-05 to 10-24)

- [X] 1.0 State-path resolver (12 tests).
- [X] 2.0 Write lock, proven with a concurrent test.
- [X] 3.0 Works without `fcntl`.
- [X] 4.0 / 7.0 Open, list and remove a worktree; now delivered by
  `/embo:worktree`.
- [X] 5.0 Worktree folders git-ignored.
- [X] 6.1-6.3 State survives worktree removal; suite green; CHANGELOG.
- [X] 8.0 Corrections from a worktree land in the main tree.
- [X] 9.1, 9.3, 9.5-9.7 Command written and run live from the main tree:
  open, shared index (no re-index), shared corrections, list, refused
  dirty remove, clean remove; docs updated. (2026-10-20)
- [X] 6.4 From a `claude --worktree` session the main-tree index (267
  files, no re-index) and the shared claude-mem history were visible.
  (2026-10-24)
- [X] 9.4 Run from inside a worktree, the command refused to nest. The
  absent-tool refusal cannot be triggered on current builds (the tools
  are deferred, never absent); the gate was fixed to load the tool first
  and checked with a probe. (2026-10-24)

## Open

- [~] 9.8 The command shows the `worktree.baseRef` JSON, names both
  settings files and offers to add it (user approves the write). Written,
  not run live. [verify: manual-run-claude]
- [ ] 8.2 Resolve the claude-mem MCP `project` parameter the same way
  FR-4 resolves `.claude`: a worktree session must pass the main tree's
  project name to `search`/`work_state_write`/`get_observations`, not
  its own launch directory's last path segment. `/embo:start` Batch B
  instructs the model to derive `project` from "the launch directory's
  last path segment", with no main-tree resolution step — unlike
  `capture-correction.sh`'s `--git-common-dir` resolution (closed above
  for corrections.jsonl), there is no hook here; the model supplies the
  string itself. A worktree's directory name (e.g.
  `feat-068-start-ux-token-efficiency`) differs from the main tree's
  (`embo`), so a `work_state_write` from inside that worktree lands in
  a different project bucket and is invisible to a later main-tree
  session's `/embo:start` work-state check. [verify: manual-run-claude]
  → found live (2026-11-26): a prior session in worktree
    `feat-068-start-ux-token-efficiency` left 11 items of carried work;
    the next `/embo:start` in the main tree reported "Nothing open yet"
    for work state. Not yet fixed.
