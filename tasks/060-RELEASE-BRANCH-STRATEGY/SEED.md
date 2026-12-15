# 060: Separate "released" from "latest development" — Seed

**Status**: Not started (run /embo:prd to begin).
**Origin**: raised 2026-09-03 while deciding whether to merge PR #65.

## Problem

Today `main` doubles as both the integration branch (everything merges
here) and the release branch. There is no branch whose HEAD reliably
equals "the last GA release." A change is indistinguishable from a
released change the moment it merges.

Consequence: a consumer who tracks the default branch — installed via a
branch ref (`/plugin marketplace add povesma/embo#main`) or a directory
source — receives unreleased, potentially half-finished changes as soon
as they land. (Note the scope: a user who installed the normal pinned
way does NOT auto-update — third-party marketplaces have auto-update off
by default; see task 035. So the leak affects branch-tracking / preview
consumers, not the whole install base. Still worth closing, because
`main` being ambiguous is the root issue.)

## Goal

Establish a branch (or tag) discipline where **"released" is a distinct,
identifiable state** from "latest development", so:

- A consumer can point at "released only" and never see unreleased work.
- A consumer can opt into a "preview / staging" stream deliberately.
- `main`'s HEAD (or the latest tag) unambiguously means "the current GA
  release."

## Proposed direction (the raised idea)

A long-lived `staging` (or `develop`) branch:

- All feature PRs merge into `staging` first.
- A release is: merge `staging` → `main` **and** publish the release in
  the same step.
- `main` then means "released only."

## Options to weigh (rank by KISS / maintainability)

1. **Staging branch (the raised idea).** Git Flow-style. `main` =
   released, `staging` = integration. Clear separation; standard model.
   Cost: a second long-lived branch to maintain and keep in sync —
   overhead that pays off with a stream of contributor PRs, less so for
   a solo/small maintainer.
2. **Tag-based release, single branch.** Keep merging to `main` as the
   integration branch, but define **released = tagged** (`vX.Y.Z`).
   Tell users to install a tagged ref, not the branch. `main` moves
   freely; only tags are "official." Less machinery than a second
   branch; achieves the same "released is identifiable" property. The
   marketplace source would need to resolve to a tag/release, not the
   branch tip.
3. **Do nothing / docs only.** Document that users should pin to a
   released version and not track `main`. Cheapest; relies on user
   discipline; does not fix the ambiguity of `main` itself.

## Constraints (verified elsewhere, shape the design)

- `/plugin update` keys on `plugin.json`'s `version`; an unchanged
  string reports "already at the latest" (task 035). So **any release
  path must include a version bump** — merging code alone does not
  deliver a release to pinned users.
- `embo-deliver release` mode already does tag + GitHub Release, and it
  **verifies** the version bump is present but does not perform the bump
  itself (the G-series hardening in 0.2.10, task 058). A staging→main
  flow must therefore bump the version before/at merge, not rely on the
  release step to do it.
- The marketplace source lives in `.claude-plugin/marketplace.json`
  (`source: ./plugin`). What "released" resolves to for a normal install
  is central to any option here and must be pinned down before
  designing (does the marketplace point at a branch, a tag, or the repo
  tip?).

## Open questions for the PRD

- Which consumer install modes exist today, and which of them
  auto-track the default branch? (Determines who actually sees the
  leak.)
- Does the marketplace resolve to `main`'s tip, or to a tag/release? Can
  it be pointed at a release?
- Solo vs. multi-contributor cadence — does the PR volume justify a
  second long-lived branch (option 1), or is tag-based release
  (option 2) enough?
- How does `embo-deliver`'s `release` mode change under a staging model
  — new `base`, a pre-merge version bump step, or a new mode?

## What happened without a defined integration base (0.4.0)

With no decision here, an ad-hoc integration branch became the real
trunk:

- The 0.4.0 release delivery stopped at "open PR" (`gh` signed in to an
  account without access). The failure was reported only in that turn,
  so nothing carried it forward.
- New work was then based on the unreleased `release/0.4.0`, and later
  merged into `dogfood/0.4-integration`. The installed dogfood plugin
  reads that branch's worktree, and the dogfood CLAUDE.md told the agent
  to merge finished work there. So nothing ever needed `main`: 86
  commits accumulated off it.
- Fixed for 0.4.0 by a recovery re-run of the delivery: PR #77, tag
  `v0.4.0`, GitHub Release, all on `origin/main` (`ea324e1`).

**Still to do from that cleanup** (full analysis: three review reports,
not committed; their conclusions are below):

- Publish the post-0.4.0 work from `dogfood/0.4-integration` as separate
  PRs, each built from the current `origin/main` and copied file by file
  (PRs are squash-merged; five merges hide hand-resolved conflicts):
  1. the examine fix (task 031) — story 6.0 still needs a live
     `manual-run-user` confirmation (items 6.2, 6.3); not yet ready.
  2. the closing-choice check (task 047) — its named false-positive
     blocker is fixed (2026-11-26, `5c11c0d`); ready on that front.
  3. start-up UX, session state and the statusline (tasks 071, 070,
     061, plus 036's task-list shape), after 070 story 10.0 and the
     owner's live checks — 070 item 10.1 is decided and built (data
     file on by default, a flag file turns it off); still open from
     story 10.0: 10.2 (remove the consumer's name from shipped code)
     and 10.3 (REFERENCE.md: the data file and the new hooks).
  4. the shape guard (task 027) — item 6.8 is fixed (`86142c7`). Item
     6.9: the guard no longer refuses paths outside the project at all;
     Claude Code's own permission flow decides instead (`da53696`, on
     `feat/027-no-outside-path-refusal`, tests 227/227, not yet seen
     live). Item 6.11's settings allow-list was dropped with it. Item
     6.10: the six named quoted-text cases are fixed (`86142c7`), but a
     quoted `PATH=`-style grep pattern taken for an environment-variable
     prefix was seen live afterwards and is still open.
- Never publish: the command-text log and its removal (`c9ac17f`,
  `8e0d6c1`), the private dogfood-setup note in CLAUDE.md (`c2d4512`),
  and the rule bench while it depends on a private local service.
- Feature branches that dogfood was merged into carry its whole history:
  `feat/070-wrapup-ends-session` held 44 commits not on origin
  (2026-12-10), `c2d4512` among them. Never push such a branch as is;
  build each PR from `origin/main`.
- ~~Before any of those PRs: remove private tool names (the session
  monitor and the pane driver) from the 061 seed, the 047 research doc
  and `plugin/statusline.sh`.~~ **Done (2026-11-26, `f896f54`):** also
  found and scrubbed in three more files the same sweep missed on
  first pass — `plugin/statusline.test.sh`, the 047 PRD/tasks/
  tech-design docs, and `tools/rule-bench/README.md`.
- Local `main` was fast-forwarded to the dogfood tip; after the squash
  merge it no longer matches `origin/main`. It is never pushed; reset it
  to `origin/main` when convenient.
- 58 local branches are fully absorbed; 9 of them only through the
  dogfood branch, so delete those only after the dogfood work is
  published. `feature/005-fix-save-memory` holds the test agents (task
  033); `feat/061-statusline-multiline` holds an unpublished usage-limit
  row; `feat/001-prd-claim-evidence` holds the claim-evidence rule and
  the 018 Part B PRD, local only.

## Related

- Task 035 (plugin update awareness) — the auto-update-off fact and the
  `/plugin update` version-keying constraint.
- Task 058 (release hardening) — the deliver/release mechanism this
  strategy sits on top of; hardened the `release` mode's checks.
- Task 043 (one-shot release) — introduced the `release` delivery mode.
- `.claude-plugin/marketplace.json`, `plugin/.claude-plugin/plugin.json`
  — the manifests a release bumps.

## Recommended next step

Run `/embo:prd` to expand this, then `/embo:research:examine` on the
resulting options (staging branch vs. tag-based release vs. docs-only)
against how embo is actually installed — this is a process change with a
long-term maintenance effect, worth an independent second opinion before
committing.
