# 025-DECIDE-OR-ASK-rule — Task List

The DECIDE-OR-ASK rule in `plugin/commands/start.md` is the single
boundary for when the agent acts alone and when it asks.

## Facts to keep

- Based on research into reversibility levels (idempotent, reversible,
  compensable, irreversible), "trapdoors" (choices that look reversible
  but freeze once data or callers depend on them), and asking only real
  blockers, always with a recommendation.
- Always ask first: force-push, merge to a shared base, push to a shared
  or deploy branch, deploys, deleting data or branches, external
  messages, background or scheduled jobs, bulk actions, trapdoors.
  Shared state is judged by effect, not by command name.
- A grant covers only the current request.
- **Speed is the goal.** embo exists to make development faster than the
  user working alone; every question costs a round-trip. Inside an
  approved plan the agent takes the next step and reports, and asking
  whether to continue is a failure. The user is never asked to fetch
  what a peer session, a tool or a file can supply.
- Prose alone does not hold this rule. In the 0.4.0 reconciliation
  session the agent broke it while the checklist was injected every
  turn: it asked whether to run local, recoverable steps of an approved
  plan. A possible enforcement, conditional on bench probe p4, is the
  turn-end refusal in task 047 item 11.8.

## Decisions

**One boundary.** The separate "stop after the requested action" rule was removed and its
one supported clause moved into DECIDE-OR-ASK. Reasons:

- The two rules contradicted each other on commits and feature-branch
  pushes.
- The stop rule caused needless handoffs and had no recorded case where
  it prevented harm; it never had a checklist, so it was never measured.
- Plain deletion would have lost three things, which were kept: deploys,
  re-index and cleanup on the ask-first list; plain pushes to a shared
  branch; "earlier approval does not carry forward".

**Open risk:** models more often overreach than over-ask, and the
removed rule's successes left no trace. Subtask 3.3 measures this.
**Not decided:** a hook that gates the ask-first action class; the
main-branch guard (task 055) covers part of it.

## Done (2026-05-30)

- [X] 1.0 DECIDE-OR-ASK rule in the session rules and in the hook's rule
  list. → hook output contains the tag, exits 0
- [X] 2.0 README: no per-rule list exists, nothing to add.

## Open

- [~] 3.0 One boundary rule. [1/4]
  - [~] 3.1 `start.md`: remove the stop rule, widen "Always ask first",
    add "A grant covers only the current request". → done;
    `behavioral-reminder.test.sh` 30/30, `subagent-rules.test.sh`
    27/27; no reference to the removed rule left. [verify: code-only]
  - [ ] 3.2 Live session loading the plugin from this working tree: the
    main session and a spawned subagent both receive the new text.
    [verify: manual-run-claude]
  - [ ] 3.3 Measure shared-state actions taken or asked about, through
    the turn-end log (task 047, subtask 10.3). [verify: manual-run-claude]
  - [ ] 3.4 CHANGELOG entry at the next release. [verify: code-only]
