# 018-code-privacy-enforce: Enforced commit and push privacy - PRD

**Status**: Draft (amended 2026-11-15: enforcement layer added;
amended 2026-11-16: nothing is committed, and a missing policy is
reported in one line, never blocking work or a push — user decision)
**Created**: 2026-05-05
**Author**: dpovesma + Claude

---

## Wider Context / Higher Goal

A push publishes. Commits pushed to a hosted repository can stay readable
after deletion (fork networks, fetch by hash), and secret scanners do not
catch confidential prose. embo's core principle is "enforce, don't ask":
a rule the model is only asked to follow will eventually be broken. The
user's own push rules exist today only as prose, and several projects
have already leaked or nearly leaked under them. The goal is that no
embo-managed repository can commit or push private content, or push to
an unvetted remote, without a deterministic check stopping it, at a cost
low enough that nobody is tempted to bypass it.

## Context

This feature has two layers:

- **Part A — shareability pass in the planning commands (shipped).**
  `/embo:prd`, `/embo:tech-design` and `/embo:impl` carry a mandatory
  sanitization step: a claim must be shareable, not only true.
  — verified via: `plugin/commands/prd.md` Step 5.6 (loaded 2026-11-15)
- **Part B — enforced commit and push privacy (this amendment).** Part A
  is a read-through by the model, which is exactly the kind of rule that
  fails under load. Part B adds a per-repository policy and a checker
  run by git hooks and by a Claude Code hook, so the wrong commit or
  push fails loudly whether or not the model remembers.

### Evidence (cross-session input, sanitized)

Gathered from the user's active sessions in eight distinct repositories
(project names, addresses, ids and key formats withheld on purpose):

1. **Public-fork leak.** Planning docs and a login-script template were
   pushed to a public fork before any policy existed. A fork of a public
   repository cannot be made private, and nobody checked visibility or
   fork status before the first push.
2. **History rewrites do not undo a push.** After a rewrite plus
   force-push, and after branch deletion, the host still served the old
   commits by hash. Only the host's support can purge them.
3. **A pushed doc recorded old commit hashes,** handing readers the key
   to fetch the pre-rewrite commits.
4. **Stale local state misread as truth.** A session concluded "never
   pushed" from local remote-tracking refs after the tracking ref had
   been deleted; the remote still had the branch. Another asserted
   fork/visibility facts from memory and was wrong.
5. **Wrong author email** on the first commits, noticed only after push.
6. **A local-only log was tracked for about 20 commits** because it
   looked like ordinary tooling; committed design docs even quoted it.
   Removing it needed a full history rewrite and remapping of cited
   commit ids. A push-time check would have been too late — the commit
   itself was the problem.
7. **Broad staging nearly swept in private files:** untracked planning
   folders, generated-footer churn in unrelated files, an untracked
   helper a read-only subagent had added, capture logs holding raw
   command output with machine paths.
8. **Months of pushes with no policy file** in one repository; the
   "no push without a policy" rule was enforced only once a session
   happened to notice.
9. **An existing push gate broke in a git worktree:** it looked for the
   hook file at a fixed path relative to the working directory, which
   does not exist in a worktree. A gate that cannot be satisfied from a
   worktree trains users to bypass it.
10. **Not sensitive after a full read:** selectors of a public sign-in
    page and a template with placeholders only. A checker that blocks
    these would justify the overhead complaint.
11. **A policy file can itself disclose private facts** (user, 2026-11-15):
    a committed never-publish list reveals the untracked file structure
    and where secrets are kept; an allowed-remotes list reveals private
    host addresses.

Overhead limits stated by the sessions: under about 1-2 s per commit;
staged changes only, never a full-history scan per commit; no network
call per commit; no prompt per commit (one confirmation per push, with
the file list, is acceptable); folder-level entries, not per-file; local
commits lighter than pushes.

### Current State (observed)

- A PreToolUse hook already recognises `git push` for the protected
  branch guard, but its reader returns destination branch names only:
  it drops the remote name and URL and returns nothing for `--tags`.
  Part B must **extend** it (remote identity, tags, push range), not
  reuse it as is. — verified via: `plugin/lib/git-command-lib.sh`
  `gcl_push_targets` lines 233-267, 2026-11-15
- `embo-deliver` runs `git commit`, `git push` (branch and tag) and
  `gh pr create` inside the script, so a PreToolUse hook sees only the
  `embo-deliver` call, never the push. — verified via: `grep` of
  `plugin/bin/embo-deliver` lines 318, 341, 344, 400, 470, 2026-11-15
- The approve hook can refuse a Bash call with a reason the model reads
  (shape guard). — verified via: `plugin/hooks/approve-compound.sh`,
  live refusal of `ls "$(pwd)"`, 2026-11-15
- `embo-deliver` stages files only by explicit name and runs commit,
  push and PR after one plan approval. — verified via: `README.md`
  §Rapid delivery, 2026-11-15
- No embo component installs git hooks, reads a privacy policy, or
  queries a remote's visibility or fork status.
  [assumption, verify in tech-design]
- One user project already runs a working checker with the policy block
  format reused below (fenced `privacy-policy` block; never-publish
  entries are prefix-or-exact). — verified via: cross-session report,
  2026-11-15

### Past Similar Features (from claude-mem)

- Task 055 (protected-branch guard): one PreToolUse hook plus a git
  command reader; refuses edits/history changes on a protected branch.
  Part B reuses its push recognition.
- Task 027 FR-8 (shape guard): refusal with a rewrite hint, adopted
  after a prose rule failed in a single session.

## Problem Statement

**Who**: Every user running embo in a git repository, and the agents
(main and subagents) acting for them.
**What**: Nothing deterministic stands between a staged private file, a
wrong author email or an unvetted public remote and a permanent push.
**Why**: A push cannot be taken back; the evidence shows leaks happen
through ordinary-looking files, stale local state and forgotten policy.
**When**: At the first commit of a new repository, at every commit, and
at every push — from the agent or from the user's own terminal.

## Goals

### Primary Goal
Every commit and push in an embo-managed repository that has a policy
passes a deterministic privacy check, and a push to a remote not on the
allowed list, or carrying never-publish content, is refused. A missing
policy is reported in one line and never blocks work or a push.

### Secondary Goals
- The policy itself leaks nothing: sensitive entries stay local-only.
- Claims about what is published come from the live remote, never from
  local state or memory.
- The per-commit cost is measured and stays small enough to keep.

## User Stories

### Epic
As an embo user, I want commits and pushes checked against my
repository's privacy policy automatically, so that private content and
unvetted remotes are stopped before anything is published.

### User Stories

1. **As a** user starting work in a repository
   **I want** embo to detect "no policy", "remote is a fork" and "remote
   is public" before the first commit
   **So that** I decide visibility while it is still a choice.

   **Acceptance Criteria**:
   - [ ] `/embo:init` and the first agent commit report the policy
     state, the remote's live visibility and fork status.
   - [ ] With no policy, embo says so in one line and continues; it
     writes a policy only when the user asks.
   - [ ] A fork of a public repository is flagged as unable to become
     private.

2. **As a** user
   **I want** the whole policy kept outside the tracked files
   **So that** the policy does not disclose my private structure.

   **Acceptance Criteria**:
   - [ ] No policy file is committed. The whole policy lives inside the
     repository's git directory, which git never tracks.
   - [ ] A parse error, an unknown key, or an entry that is not a valid
     path is reported with the line at fault; it does not block a commit
     or a push. One fixture test per case.
   - [ ] Committed files that describe the private structure, first of
     all `.gitignore`, are checked: an ignore entry that
     matches a local-only never-publish entry or private term is
     reported, and embo puts such exclusions in the repository's local
     exclude file (inside the git directory, never committed) instead.

3. **As a** user
   **I want** every commit checked quickly against the policy
   **So that** a private file never enters history (rewrites are costly
   and do not undo a push).

   **Acceptance Criteria**:
   - [ ] The pre-commit check covers staged additions and changes, and
     lists already-tracked files under each never-publish entry (a
     per-entry lookup, not a whole-tree scan).
   - [ ] It checks never-publish paths, a pinned list of secret formats,
     a local private-terms list, home-directory paths, and the author
     email against the policy pattern. The secret-format and home-path
     patterns are listed in the tech design, each with a fixture.
   - [ ] Output names the file, the check and the line number only —
     never the matched text. An author-email finding names the
     identity source instead of a file.
   - [ ] Full 40-character commit hashes in added lines are reported (a
     pushed doc recording old hashes re-exposes rewritten commits);
     non-blocking by default, blocking when the policy says so.
   - [ ] Fixtures for a placeholder-only template and for public page
     selectors produce zero findings.

4. **As a** user
   **I want** every push checked on exactly the commits being sent
   **So that** nothing unvetted is published.

   **Acceptance Criteria**:
   - [ ] A missing policy is reported in one line; the push is not
     refused for that reason.
   - [ ] A remote not on the allowed list refuses the push. The remote
     is identified by its resolved push URL (rewrite rules and a
     separate push URL applied), not by its name.
   - [ ] The remote's visibility and fork status are read live from the
     host; a mismatch with the declared visibility refuses the push.
     If the host cannot be reached, the push is refused unless the same
     remote was verified within a short window stated in the tech
     design; that fallback is logged. Tests use a stub for the host.
   - [ ] Every commit in the range is checked, including author emails;
     tags are covered.
   - [ ] Every embo path that pushes runs the check first: the git
     pre-push hook, the Claude Code layer for agent `git push`, each
     push inside `embo-deliver` (branch and tag), and `gh` commands
     that push (repository create with push, PR create on an unpushed
     branch).
   - [ ] A worktree scenario test passes: the hook is found and runs
     when the push starts in a linked worktree.

5. **As a** user
   **I want** to choose whether embo installs the git hooks, and to be
   reminded when they are missing at moments that matter
   **So that** I stay in control of my repository's setup and a missing
   hook does not go unnoticed.

   **Acceptance Criteria**:
   - [ ] `/embo:init` offers to install the hooks and shows what it adds;
     nothing is installed without the user's choice.
   - [ ] Installation targets the repository's real hooks folder (worktree
     safe, honours a configured hooks path) and runs any existing hook
     too, instead of replacing it.
   - [ ] The hook state is re-checked at these moments: `/embo:start`,
     before any agent commit or push, before an `embo-deliver` push, and
     before the first push of a repository.
   - [ ] When the hooks are absent, agent-issued commits and pushes still
     run the same checker through the Claude Code layer, and the user is
     told that pushes from their own terminal are unchecked.
   - [ ] The Claude Code layer refuses agent commands that switch the
     check off or move around it: skipping hooks (`--no-verify`),
     changing the hooks path, and adding or changing a remote, unless
     the checker approves the new remote.
   - [ ] "First push of a repository" is tracked by a marker in the
     local policy part; the tech design states when it resets.
   - [ ] The docs state plainly that a push from the user's own terminal
     with hooks declined or skipped is unchecked, and that branch
     protection on the host is the only backstop for it.

6. **As a** user who finds a leak
   **I want** a fixed response procedure
   **So that** a session does not make it worse.

   **Acceptance Criteria**:
   - [ ] A history-scan mode, separate from the per-commit check and
     never run per commit, reports never-publish matches and private
     terms in already-pushed commits.
   - [ ] On a leak, embo stops pushing, reports the full commit hashes to
     the user in the session only, never writes them into a committed
     file, and does not attempt a fix by further pushes; it points to
     the host's support for purging.

## Requirements

### Functional Requirements

Part A (shipped, unchanged): the planning commands carry a mandatory
sanitization step, defer to a project "Documentation Sanitization" rule
when one exists, allow drafts to hold private values until
`Status: Complete` (not for impl evidence notes), and state that the
step is orthogonal to the reality-check pass. Budgets: terse bullets, a
few lines per command.

Part B:

1. **FR-7 Local-only policy.** The whole policy lives in the
   repository's git directory and is never committed (allowed remotes,
   never-publish paths, private terms, author email). Never-publish
   entries are prefix (trailing `/`) or exact path; no globs. A missing
   policy or a policy error is reported in one line; it never blocks a
   commit, a push or other work (user decision 2026-11-16).
   - **Priority**: High
   - **Rationale**: evidence 1, 8, 11.
2. **FR-8 Commit check.** Runs on staged changes plus a per-entry
   lookup of tracked files under each never-publish entry; content
   checks on added lines only; author email checked against the policy
   pattern. No network. Prints file, check name and line only.
   - **Priority**: High
   - **Rationale**: evidence 3, 5, 6, 7.
3. **FR-9 Push check.** Runs on exactly the commits and tags being
   pushed, taking the remote identity and the range from what git hands
   the pre-push hook; when a policy exists, refuses a remote
   (by resolved push URL) off the allowed list, a live visibility/fork
   mismatch, and any FR-8 finding in the range. Fails closed when the
   host cannot be reached, except for a remote verified within a short
   stated window (logged). Network calls carry a time limit and print
   progress. Works from a linked worktree.
   - **Priority**: High
   - **Rationale**: evidence 1, 2, 5, 9.
4. **FR-10 Every push path, activation and re-check.** Hook installation
   by user choice at `/embo:init`; re-checks at the moments in story 5.
   Every embo path that pushes calls the checker itself: the pre-push
   hook, the Claude Code layer for agent `git push` and pushing `gh`
   commands, and `embo-deliver` before each branch and tag push. The
   Claude Code layer refuses agent commands that skip hooks, change the
   hooks path, or add/change a remote the checker has not approved.
   - **Priority**: High
   - **Dependencies**: the protected-branch guard's push reader,
     extended with remote identity, tags and range.
5. **FR-11 Repo-start detection** of no policy / fork / public,
   reported in one line; a policy is written only when the user asks.
   - **Priority**: High
6. **FR-12 Live remote truth.** Any statement about what is published is
   made from a live query of the remote; local tracking refs and memory
   are never the source. The checker exposes a read-only remote-state
   report.
   - **Priority**: Medium
   - **Rationale**: evidence 4.
7. **FR-13 Leak response** as in story 6, including the rule that no
   committed file records leaked commit hashes.
   - **Priority**: Medium
   - **Rationale**: evidence 2, 3.
8. **FR-14 Task docs committed by default** (user decision 2026-11-15).
   A repository keeps them out by listing the tasks folder as
   never-publish; docs-first is unaffected either way. embo's own
   repository keeps its task docs public and declares that in its
   policy.
   - **Priority**: Medium

### Non-Functional Requirements

1. **NFR-1 Performance**: commit check median under 1 s and never over
   2 s on a staged diff in a repository of several thousand files;
   measured by a test, not asserted.
2. **NFR-2 Security**: no output path prints a matched value; the
   checker sends no file content to any network service.
3. **NFR-3 Usability**: at most one confirmation per push; none per
   commit; folder-level policy entries; known-safe content (placeholder
   templates, public selectors) is not flagged.
4. **NFR-4 Portability**: Bash and `jq` only; works in worktrees and
   coexists with other hook managers.

### Technical Constraints

- Must integrate with: the protected-branch guard's push recognition,
  the approve hook's refusal output, `embo-deliver`, `/embo:init`,
  `/embo:start`.
- Should follow patterns: refusal with a rewrite hint; sibling
  `*.test.sh` fixture tests; fail loudly, never silently allow.
- Cannot change: the user's existing hooks — install chains, never
  replaces.

## Open Before Tech Design

### Policy-file disclosure (analysis 2026-11-15)

A committed policy file can disclose more than it protects, even when
trimmed to "public-safe" fields: its existence signals hidden parts; a
"local part required" flag says hidden rules exist; a publishable-path
list reveals the withheld structure by subtraction; the author-email
pattern reveals the account scheme; the check command reveals tooling.
In the split design the blocking rules are local anyway, and a clone
with no policy already refuses every push, so the committed part adds
almost no protection. In a private repository it adds little risk; in
a public one every field is public forever. **Conclusion: the
least-disclosing design keeps the whole policy outside the tracked tree
(the repository's shared git directory, plus an optional user-level
default) and commits nothing.** Decided (user, 2026-11-16): nothing is
committed, and a missing policy never blocks work or a push.

### Review findings to fold in (two-pass examine, 2026-11-15)

Push still reaches the remote unchecked unless fixed first:
1. The privacy gate is a separate hook that fails closed; the
   protected-branch guard fails open on internal errors and must not be
   extended for this.
2. Every publishing call site is listed and checked, including `gh pr
   merge` and `gh release create` inside `embo-deliver`, the commit,
   push and PR steps of `/embo:git`, and `/embo:wrapup`'s commit
   handoff. Commit messages, PR titles and bodies, and release notes are
   content and are checked too.
3. One push is checked once: deny wins regardless of hook order, and a
   once-per-push marker stops the three layers re-checking.
4. A new push-info reader returns remote, refspecs and flags; no
   remaining "reuse" wording.
5. Pre-push all-zero object names: a new ref scans only commits not on
   any remote-tracking ref; a delete skips the content scan but still
   checks the remote; tags are peeled to commits.
6. A remote that is a fork of a public repository is a hard refusal for
   non-publishable content even when the host reports it private
   (forks share the object pool; commits are fetchable by hash).

Robustness:
7. The agent layer is stated as best-effort; host web/API writes,
   aliases, `-c` config and environment tricks are accepted residual
   risk; agent host-API write tools are refused; an integrity check
   confirms the hooks path and installed hook are unchanged.
8. Overhead: one `git ls-files` call for never-publish lookups, a
   benchmark test, and a budget for the added cost on every non-git
   shell call.
9. The host-result cache window is a fixed number in the PRD, stored in
   its own file, with an explicit logged override.
10. Policy state, first-push marker and cache live in the shared git
    directory so linked worktrees see one state; worktree folders inside
    the repository tree are excluded locally.
11. Hook install chains to existing hooks or hook managers and reports
    "hooks inactive" loudly at session start.
12. Allow-list entries are exact (file, check, line fingerprint), each
    with a reason, logged on use, and capped.
13. An ignore entry moved to the local exclude file gets a matching
    never-publish entry.
14. Subagent pushes are stated to pass the same layer; requirement ids
    get a task prefix (they collide with task 027's FR-8).

## Out of Scope

- Secrets printed into a session transcript (unredacted exports, tool
  output). A real leak class reported by two sessions, but it is not a
  commit or push; separate task.
- Purging already-published commits from a host.
- CI-side scanning, LLM or network classification of content.
- Rewriting history automatically.

## Success Metrics

1. Agent pushes to a remote off the allowed list (policy present):
   refused in every fixture test (host stubbed) and in one live check
   per push path (git hook, agent push, `embo-deliver`).
2. Commit-check time on the fixture repository: median under 1 s.
3. Known-safe fixtures (placeholder template, public selectors): zero
   findings.

## References

### From Codebase
- `plugin/hooks/main-branch-guard.sh`, `plugin/lib/git-command-lib.sh`
  — push recognition to reuse.
- `plugin/hooks/approve-compound.sh` — refusal-with-reason pattern.
- `plugin/bin/embo-deliver` — the delivery path that must call the
  push check.

### From History (claude-mem)
- Task 055 protected-branch guard; task 027 FR-8 shape guard.

---

**Next Steps**:
1. Review and refine this PRD
2. Run `/embo:tech-design` to create technical design
3. Run `/embo:tasks` to break down into tasks
