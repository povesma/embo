# 036: Token Efficiency in embo Task Files — Task List

## Relevant Files

- [tasks/036-TOKEN-EFFICIENCY-task-file-compaction/2026-07-02-036-TOKEN-EFFICIENCY-task-file-compaction-tech-design.md](2026-07-02-036-TOKEN-EFFICIENCY-task-file-compaction-tech-design.md)
  :: Technical Design — validated compaction rule + component specs
- [tasks/036-TOKEN-EFFICIENCY-task-file-compaction/2026-07-02-036-TOKEN-EFFICIENCY-task-file-compaction-prd.md](2026-07-02-036-TOKEN-EFFICIENCY-task-file-compaction-prd.md)
  :: PRD — problem statement + scope + constraints
- [plugin/commands/impl.md](../../../plugin/commands/impl.md)
  :: Evidence note format block to extend (lines 147–160)
- [plugin/commands/start.md](../../../plugin/commands/start.md)
  :: Task file reading instruction to replace (lines 439–441)
- [plugin/commands/wrapup.md](../../../plugin/commands/wrapup.md)
  :: New command file (to be created)
- [plugin/.claude-plugin/plugin.json](../../../plugin/.claude-plugin/plugin.json)
  :: Version bump 0.1.2 → 0.1.3
- [README.md](../../../README.md)
  :: Command table update (add /embo:wrapup)

## Notes

- All changes are to Markdown command files — no runtime code, no shell
  scripts, no Python.
- TDD does not apply to Markdown prompt files. All subtasks use
  `code-only` or `manual-run-claude` verification.
- Verification of command behaviour changes requires running the actual
  command in a real session, not a simulated check.
- `/embo:wrapup` compaction must never touch `[ ]` or `[~]` subtasks —
  only `[X]` subtask bodies and their evidence notes.
- The validated compaction rule lives in the tech-design and must be
  copied verbatim into both `impl.md` and `wrapup.md`.

## Tasks

- [X] 1.0 **User Story:** As a developer running `/embo:impl`, I want
  evidence notes to be compact from the moment they are written, so
  that task files do not accumulate process narration during
  implementation. [2/2]
  - [X] 1.1 Insert compact summary rule block into `impl.md` after
    line 151 (after the closing ` ``` ` of the evidence format block),
    using the exact text from tech-design §Component 1
    [verify: code-only]
  - [X] 1.2 Verify the inserted block reads correctly in context —
    confirm the bad/good examples are adjacent to the format they
    constrain and no formatting is broken [verify: manual-run-claude]
      → compact summary rule at impl.md:153–167, adjacent to format
        template; sanitization section follows cleanly [live] (2026-07-02)

- [X] 2.0 **User Story:** As a developer starting a session, I want
  `/embo:start` to skip completed subtask bodies for mostly-done task
  files, so that startup context cost scales with remaining work. [2/2]
  - [X] 2.1 Replace `start.md` lines 439–441 (unconditional task file
    read) with the two-path completeness-gated instruction from
    tech-design §Component 2 [verify: code-only]
  - [X] 2.2 Run `/embo:start` with task 032's tasks file in place
    (≥80% complete); confirm the session summary omits completed
    subtask bodies and evidence notes [verify: manual-run-claude]
      → 032 shown as "complete" with no subtask bodies; 036 shown
        with open stories only [live] (2026-07-02)

- [ ] 3.0 **User Story:** As a developer ending a session, I want
  `/embo:wrapup` to compact task files, surface uncommitted work, and
  optionally save a session observation, so that the next session
  starts lean. [0/5]
  - [X] 3.1 Create `plugin/commands/wrapup.md` with YAML frontmatter
    and three-step process: identify touched task files, compact with
    confirmation, surface uncommitted work. claude-mem observation step
    dropped — save tools are server-beta only, unavailable on worker
    runtime [verify: code-only]
  - [X] 3.2 Verify the compaction step in `wrapup.md`: run
    `/embo:wrapup` on a task file that has verbose `[X]` evidence;
    confirm the diff summary is shown and the file is only written
    after confirmation [verify: manual-run-claude]
      → diff summary shown (114→100 lines); confirmation asked; file
        written only after "Yes" [live] (2026-07-02)
  - [X] 3.3 Verify the uncommitted-work step: run `/embo:wrapup` with
    a dirty working tree (a modified file); confirm modified files are
    listed and the commit/skip choice is presented
    [verify: manual-run-claude]
      → tasks file listed; commit/skip choice presented [live] (2026-07-02)
  - [X] 3.4 Verify the safety constraint: run `/embo:wrapup` and
    confirm it does not offer to compact `[ ]` or `[~]` subtasks, and
    does not touch PRD/tech-design files [verify: manual-run-claude]
      → only [X] subtasks compacted; open stories untouched; no
        PRD/tech-design offered [live] (2026-07-02)
  - [ ] 3.5 Verify the no-modified-files path: run `/embo:wrapup` in
    a session where no task files were touched; confirm it reports
    "no task files modified" and skips to the uncommitted-work step
    [verify: manual-run-claude]

- [X] 5.0 **User Story:** As a developer using `/embo:impl`, I want RLM
  discovery to use functions that actually exist, so that context
  discovery works instead of silently failing. [2/2]
  - [X] 5.1 Replace broken exec blocks in `impl.md` Step 3a and 3c
    (`find_files_by_pattern`, `find_symbol`, `write_file_chunks`,
    `get_related_files`) with Glob tool + working `grep` exec calls;
    document available helpers explicitly [verify: code-only]
  - [X] 5.2 Deploy fixed `impl.md` to plugin cache for immediate effect
    [verify: code-only]

- [ ] 6.0 **User Story:** As a developer ending a session, I want
  `/embo:wrapup` to detect session information missing from the docs
  tree — docs-first violations, task progress not yet reflected in
  task files, decisions or findings with no doc home — and propose the
  doc updates, so that the next session resumes from the docs, not
  from conversation memory. [4/6]
  - [X] 6.1 Add the detection step to `plugin/commands/wrapup.md` per
    tech-design §Component 3 step 2: goal statement, the three flag
    categories, proposals routed to the doc type whose rules cover the
    information, applied only on confirmation [verify: code-only]
      → Goal section + Step 2 (detect, three flag categories, confirm
        gate) added; steps renumbered 1–5; compaction unchanged [live]
        (2026-08-27)
  - [X] 6.2 Run `/embo:wrapup` after a session with untracked task
    progress (a completed subtask not yet marked); confirm the update
    is proposed and applied only after confirmation
    [verify: manual-run-claude]
      → live run 2026-09-01: flagged unrecorded init-fix docs, stale
        4.1, missing README row; all updates applied only after
        AskUserQuestion confirmation [live] (2026-09-01)
  - [ ] 6.3 Run `/embo:wrapup` after a session with a change not
    covered by any doc; confirm a docs-first violation is flagged
    [verify: manual-run-claude]
  - [X] 6.4 Extend the detection step with a reference-rot sweep: flag
    doc references (paths, tools, tasks) that no longer resolve
    [verify: code-only]
      → added to Step 2 flag list, scoped to docs touched this session
        per the modified-files-only constraint [live] (2026-08-27)
  - [X] 6.5 Extend the detection step to flag session corrections not
    yet reflected as workflow rules [verify: code-only]
      → added to Step 2 flag list [live] (2026-08-27)
  - [ ] 6.6 Verify wrapup self-idempotency: run it twice in a row;
    the second run proposes and writes nothing
    [verify: manual-run-claude]

- [ ] 7.0 **User Story:** As a user running `/embo:init` on a repo
  with a large task tree, I want initialization to complete without
  reading task docs into the main context, so that init cannot
  overflow the context window. [1/2]
  - [X] 7.1 Replace init.md Step 4d per-file reads with name-only
    Glob counts + recent folder names; bound the session-scout scan
    by decision relevance [verify: code-only]
      → shipped in 0.2.9 (catalogue-only Step 4d; scout stops when
        older files cannot change the recommendation) [live]
        (2026-09-01)
  - [ ] 7.2 Run `/embo:init` on a repo with a large tasks/ tree;
    confirm no task doc is read inline and the summary still reports
    counts [verify: manual-run-claude]

- [X] 4.0 **User Story:** As an embo plugin user, I want the version
  bump and README update to be in place so that `/plugin update`
  delivers this feature. [2/2]
  - [X] 4.1 Bump the plugin version at ship time so `/plugin update`
    delivers the feature [verify: code-only]
      → 0.2.9 shipped with the wrapup detection (PR #59, tag v0.2.9)
        [live] (2026-09-01)
  - [X] 4.2 Add `/embo:wrapup` row to the command table in `README.md`
    with a one-line description consistent with the other entries
    [verify: code-only]
      → row added under Development [live] (2026-09-01)

- [ ] 8.0 **User Story:** As the maintainer, I want task lists to hold
  only the current state, so that they stay short and nothing obsolete
  is read. The 3.0 rule only shortens notes under `[X]` items (114 → 100
  lines when tested); it keeps finished history and replaced plans.
  [1/7]
  - [X] 8.1 Cut the 7 task lists changed on the feat-068 branch (020,
    025, 027, 032, 041, 047, 071). → 2,202 → 383 lines; private details
    removed (2026-11-24). The 025, 027 and 071 cuts live on the 068
    branch, which holds the code those lists describe.
  - [~] 8.2 Same cut for the remaining task folders, a few per batch,
    each batch shown to the maintainer before commit. → batch 1 (016,
    017, 038, 051, 062): 1,871 → 252 lines; open items 20 → 8, each
    drop a story header, a duplicate or a stale `[~]` (2026-11-24); 32
    lists left [verify: code-only]
  - [~] 8.3 Rule changed to "current state only" in the tech-design,
    `wrapup.md` and `impl.md` (write-time part, about +80 tokens).
    [verify: code-only]
  - [~] 8.4 Run `/embo:wrapup` after a session that finished subtasks;
    the list ends in the shape, open items are kept, and a second run
    changes nothing. [verify: manual-run-claude]
    → run 1 (2026-11-25, headless, this branch's plugin via
      `--plugin-dir`, on the 070 list in the 068 worktree): 273 → 108
      lines, in the shape; 20 open items → 14 kept, 4 story headers, 7.2
      and 7.4 merged into 7.1 and 7.3; only that file changed. The run's
      own report was not captured (the pasted command broke across
      lines). One new fact blamed a plugin mismatch without naming the
      test as the cause; fixed by hand.
    → next: run 2 from the 068 worktree, file hash before it
      `a832b74020a120ae58077456a88df7e42dd399f0`; pass = unchanged hash:
      `claude -p "/embo:wrapup" --plugin-dir
      ../feat-036-task-lists-current-state/plugin --permission-mode
      acceptEdits --permission-prompts none --allowedTools
      "Bash(git diff *)" > tmp/wrapup-run2.txt` (one line)
    → run 2 (2026-11-25) ran from the main folder, not the 068
      worktree: it reported "no task lists are modified" and never read
      the 070 list, so idempotency is still untested.
  - [ ] 8.6 The rule does not fix the format of a Done line: run 1 wrote
    plain lines, the manual cuts kept `[X]`. Pick one and state it in the
    rule, or two runs can disagree. [verify: code-only]
  - [ ] 8.7 This branch's `wrapup.md` (from `main`) has no
    `embo-session-state` calls; the 068 branch's has them. Whichever
    branch merges second keeps both. [verify: code-only]
  - [ ] 8.5 `/embo:tasks` generates "Relevant Files", "Notes" and "TDD
    Planning" sections, the largest source of boilerplate. Change its
    template to the same shape. [verify: code-only]
