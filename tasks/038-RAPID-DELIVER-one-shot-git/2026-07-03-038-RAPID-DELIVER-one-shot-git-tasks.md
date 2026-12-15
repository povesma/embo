# 038: Rapid Deliver — One-Shot Git Delivery - Task List

PRD, tech-design and `BUG-*.md` files in this folder. `/embo:git
deliver` writes a plan to `tmp/git-<timestamp>.txt`; approving that file
write is the single approval; then `plugin/bin/embo-deliver` stages,
commits, pushes and optionally opens and merges a PR. Tests:
`plugin/bin/embo-deliver.test.sh`.

## Facts to keep

- The executor stages only the plan's `file:` lines with `git add --`.
  It must never contain `git add -A`, `git add .` or `git commit -a`, and
  never undoes a step (no `git reset` / `revert`).
- It must be called as a bare command (no `${...}`, `$(...)`, heredoc or
  redirect in the call), or the approval hook cannot auto-approve it.
  `$(...)` inside the script is fine.
- It works from the repo root (`git rev-parse --show-toplevel`), whatever
  the caller's directory. It has no option to pick a repository: when
  the plan's branch is checked out in another worktree, run it from
  that worktree, or git refuses the switch.
- A re-run with a new plan file and the same fields resumes a stopped
  delivery: each remote step checks for its result first (used for
  0.4.0: push no-op, then PR, merge, tag, Release).
- Exit codes: 2 bad plan or not a repo, 3 `gh` missing, 4 push failed,
  5 PR create failed, 6 merge blocked; it stops at the failing step and
  prints which steps completed.
- Files already committed are delivered with a loud `WARNING: nothing to
  stage`; an empty file list is still rejected.
- Plain `git push` only when the upstream is `origin/<branch>`;
  otherwise `git push -u origin <branch>`.
- PR title is the message's first line; the full message is the body.
- A leading `# merge is irreversible` line in a `pr-merge` plan shows in
  the write dialog; the parser ignores `#` lines.
- Opt-in needed: `Bash(embo-deliver *)`. Allowing `Write(tmp/git-*.txt)`
  (or a wider `Write(tmp/**)`) removes the only gate, and Claude cannot
  tell that the dialog was skipped.
- `deliver` first decides where the change must land to take effect. If
  that is another branch (dev, staging, release), it proposes a PR to it;
  if unclear, the plan says so.

## Done (2026-07-03 to 07-10)

- [X] 1.0-3.0 Executor: plan parsing and checks, staging, commit, push,
  PR and merge modes, safe failure (58 tests).
- [X] 4.1-4.4, 8.1, 8.2 `/embo:git deliver` builds the plan silently; the
  write dialog is the one approval.
- [X] 5.0 README, command table, version bump.
- [X] 6.1, 6.2 `deliver` is the default path in `/embo:git` and
  `/embo:impl`.
- [X] 7.1-7.3, 7.5, 7.6 Fixes found by use: target branch, working
  directory, already-committed work, PR title length, upstream mismatch.
- Live: approving the write ran stage, commit and push with no further
  prompt (2026-07-10).

## Open

- [ ] 4.5 / 8.3 Live check of the reject path: deny the plan-file
  write; nothing is staged and nothing falls back to manual git.
  [verify: manual-run-claude]
- [ ] 6.3 In a real `/embo:impl` run, finished work is offered rapid
  delivery as the default. [verify: manual-run-claude]
- [ ] 7.4 Live, two cases: (a) the change must reach a different branch
  (dev, staging, release) → a PR to it is proposed; (b) the current
  branch is itself the deploy target → a push to it is proposed.
  [verify: manual-run-claude]
- [ ] 9.1 A delivery that fails part-way must stay visible after the
  session ends. The 0.4.0 delivery pushed `release/0.4.0`, then `gh pr
  create` failed ("must be a collaborator": `gh` was signed in to an
  account without access) and exited 5 with "PR not created". The
  failure WAS reported, but only in that turn; the session ended and no
  file kept it, so later work was stacked on the unreleased branch for 86
  commits. (Finished by a recovery re-run: PR #77, tag `v0.4.0`, Release
  published.) PROPOSED by the root-cause review, not yet approved by the
  owner:
  - [ ] 9.1a On any non-zero exit, `embo-deliver` writes
    `.claude/embo_state/deliver-pending.json` (plan path, steps done,
    failed step, exit code, stderr line); a later successful run of the
    same branch and version deletes it. [verify: auto-test]
  - [ ] 9.1b The SessionStart hook prints one line per pending delivery,
    e.g. `embo: release 0.4.0 stopped at "PR create" (exit 5); release/0.4.0
    is pushed, not merged, not tagged`. Warn only, never refuse. Fold
    into an existing SessionStart hook; no new registration.
    [verify: auto-test]
  - [ ] 9.1c Exit 5 separates a permission or auth refusal ("must be a
    collaborator", "auth") from a transient failure, and says "a re-run
    will not fix this; switch the gh account" for the first. The
    recovery table in `plugin/commands/git.md` says the same.
    [verify: auto-test]
  - [ ] 9.1d Live: a delivery forced to fail at PR create is reported at
    the next session start. [verify: manual-run-claude]
