# 001-PRD-QUESTIONS: Planning Document Quality — Questions Before Writing, Claims Without Code Locations - PRD

**Status**: Amended — stories 1–3 implemented; stories 4–5 not started
**Created**: 2026-02-06
**Amended**: 2026-11-23 (stories 4–5: PRDs carry no code locations;
claim evidence kept in a separate, checkable record)
**Task ID**: 001-PRD-QUESTIONS
**Author**: Claude (via rlm-mem analysis)

---

## Context

The planning commands (PRD, tech-design, tasks) produce the documents the
rest of the workflow is built from. Two things make those documents weak:

- Unresolved uncertainties left in "Open Questions" sections, which lead to
  incomplete plans and building on unclear requirements.
- Code locations and descriptions of current code written into PRDs. A PRD
  states WHAT the product must do; the docs tree must be replayable — re-run
  from scratch, with no code or with different code, it must lead to the
  same product. File paths, line numbers and "the code currently does X"
  statements become false or meaningless on replay.

### Current State

- Planning commands ask clarifying questions through the structured
  question tool before writing, and keep "Open Questions" only for items
  that cannot be resolved (stories 1–3). [verified C-1]
- The PRD command requires a file-and-line source on every claim about
  current behaviour and lists relevant code files in the PRD. The
  tech-design command re-runs those sources. Such PRDs stop being true when
  the code changes (stories 4–5 address this). [verified C-2]
- The doc-tree pipeline documents a check that every cited file-and-line
  resolves, but no run executes it; nothing checks PRD sources
  automatically today. [verified C-3]

Evidence: [001-PRD-QUESTIONS-evidence.md](2026-02-06-001-PRD-QUESTIONS-evidence.md)

## Problem Statement

**Who**: Claude Code users creating planning documents with the planning
commands
**What**: Planning documents get created with unresolved questions, and
PRDs carry code locations that do not survive a replay
**Why**: Wastes time in iterations, risks building wrong features, and
breaks the replayable docs tree
**When**: During PRD creation, tech design, and task breakdown phases

## Goals

### Primary Goal

Planning documents are complete, actionable and replayable: questions are
resolved before writing, and PRDs state requirements and current behaviour
in product terms only.

### Secondary Goals

- Reduce planning iterations and back-and-forth
- Improve document quality by eliminating ambiguity
- Leverage AskUserQuestion tool for structured clarification
- Handle "Open Questions" sections: keep only for genuinely unresolvable items;
  incorporate answered questions into document body (no separate section)
- Align the task list's output format with `/coding:plan:tasks` (user stories,
  numbered subtasks, TDD guidelines, two-phase generation)
- Shorter PRDs, with no meaningful information lost: code facts move to the
  tech-design, claim evidence to a separate record

## User Stories

### Epic

As a Claude Code user, I want planning commands to resolve questions before
writing and to state requirements and current behaviour in product terms,
so that I get complete, actionable plans that stay valid when replayed.

### User Stories

1. **As a** developer creating a PRD
   **I want** Claude to ask me clarifying questions about product scope and
architecture options
   **So that** the PRD is complete and unambiguous from the start

   **Acceptance Criteria**:
   - [ ] PRD command uses AskUserQuestion tool when encountering unclear
requirements
   - [ ] All product scope, target users, and success metrics are clarified
before writing
   - [ ] Architecture options discovered via RLM are presented for user decision
   - [ ] Final PRD has no "Open Questions" section with unresolved items

2. **As a** developer creating a technical design
   **I want** Claude to ask me about architecture trade-offs and implementation
approaches
   **So that** the design reflects actual decisions, not assumptions

   **Acceptance Criteria**:
   - [ ] Tech-design command uses AskUserQuestion for architecture choices
   - [ ] Trade-offs between multiple approaches are presented with context
   - [ ] User selects preferred approach before design is written
   - [ ] Final design has no unresolved architectural questions

3. **As a** developer breaking down tasks
   **I want** Claude to clarify scope and complexity uncertainties before
creating task list
   **So that** tasks are well-defined and estimatable

   **Acceptance Criteria**:
   - [ ] Tasks command asks about scope boundaries if unclear from PRD/design
   - [ ] Complexity questions are resolved (e.g., "use existing X or build new?")
   - [ ] Dependencies and blockers are identified and clarified
   - [ ] Final task list has actionable, clear task definitions

4. **As a** developer reading or replaying a PRD
   **I want** the PRD to state what the product must do and how it behaves
today in product terms only
   **So that** it stays true and usable when replayed with no code or with
different code

   **Acceptance Criteria**:
   - [ ] The PRD contains no file paths, line numbers, or descriptions of how
         the code works
   - [ ] Each claim about current product behaviour carries a `[verified]` or
         `[assumption]` tag and a claim ID
   - [ ] An identifier appears only when it is itself the requirement (a
         user-facing command name, a public endpoint that must keep working)
   - [ ] A constraint that comes from existing behaviour names its baseline —
         a released version, a documented contract, or a data format; one
         whose baseline is not confirmed is tagged `[assumption]`
   - [ ] A finding that something cannot be built today appears as an
         out-of-scope line with its reason, without a code location
   - [ ] Codebase analysis still informs the clarifying questions but is not
         written into the PRD
   - [ ] The rule applies to new PRDs and to PRDs being amended; existing
         PRDs are not rewritten in bulk

5. **As a** developer relying on a PRD's claims
   **I want** the evidence for each `[verified]` claim recorded where it can
be re-checked
   **So that** no claim can be marked verified without a check behind it

   **Acceptance Criteria**:
   - [ ] The PRD command writes an evidence file next to the PRD: one entry
         per claim ID with the check performed, its source, and its date
   - [ ] Every `[verified]` claim in the PRD has an evidence entry; the PRD
         is not marked complete otherwise
   - [ ] The evidence file passes the same privacy check as the PRD
   - [ ] The tech-design command re-checks every `[verified]` entry, resolves
         every `[assumption]`, and records code locations, integration points
         and patterns in the tech-design
   - [ ] A claim found false stops the tech-design and the PRD is amended —
         the finding is not only noted in the tech-design

## Requirements

### Functional Requirements

1. **FR-1**: Mandatory clarification step in PRD command
   - **Priority**: High
   - **Rationale**: PRD is foundation for all other planning
   - **Dependencies**: AskUserQuestion tool availability

2. **FR-2**: Mandatory clarification step in tech-design command
   - **Priority**: High
   - **Rationale**: Design decisions must be explicit, not assumed
   - **Dependencies**: RLM pattern discovery working

3. **FR-3**: Mandatory clarification step in tasks command
   - **Priority**: High
   - **Rationale**: Tasks must be unambiguous for implementation
   - **Dependencies**: PRD and design already clarified

4. **FR-4**: Use AskUserQuestion tool for structured questions
   - **Priority**: High
   - **Rationale**: Better UX than conversational, forces clear options
   - **Dependencies**: Tool must support multiple questions, options, descriptions

5. **FR-5**: Handle "Open Questions" sections properly
   - **Priority**: Medium
   - **Rationale**: Answered questions belong in the document body, not a
     separate section. Only genuinely unresolvable items (e.g., "performance
     TBD after load testing") may remain in Open Questions.
   - **Dependencies**: Clarification process resolves most questions

6. **FR-6**: Align the task list's output format with `/coding:plan:tasks`
   - **Priority**: High
   - **Rationale**: rlm-mem tasks format was a skeleton; coding format has
     proven structure (user stories, numbered subtasks, TDD guidelines,
     two-phase generation with user confirmation)
   - **Dependencies**: None

7. **FR-7**: PRDs state requirements and current behaviour without code
   locations (story 4)
   - **Priority**: High
   - **Rationale**: The docs tree must be replayable; code locations go stale
     and mean nothing without the code they were written against
   - **Dependencies**: FR-8 (the evidence that used to sit in the PRD needs
     a new home)

8. **FR-8**: Claim evidence recorded in a separate file next to the PRD, and
   re-checked by the tech-design (story 5)
   - **Priority**: High
   - **Rationale**: A bare `[verified]` tag cannot be audited; the evidence
     record keeps the protection against PRDs built on false premises
   - **Dependencies**: The doc-tree pipeline's automated check covers the
     evidence file (see the doc-tree pipeline PRD)

### Non-Functional Requirements

1. **NFR-1**: User experience - Questions should be clear and actionable
2. **NFR-2**: Efficiency - Don't over-question; ask only what's genuinely unclear
3. **NFR-3**: Context - Questions should leverage RLM findings (show discovered
patterns)
4. **NFR-4**: Guidance - Question options should include trade-off descriptions

### Technical Constraints

- Questions go through the structured question tool, not conversation
- Changes to the planning commands take effect on the next prompt, with no
  rebuild
- Must keep working with the codebase index and the memory plugin

## Clarified Decisions (from user discussion)

- **Scope**: All planning commands (PRD, tech-design, tasks)
- **Question format**: ALWAYS use AskUserQuestion tool (not conversational)
- **Execution trigger**: Mandatory with "All clear, proceed" skip option
- **Open Questions handling**: Keep section only for genuinely unresolvable
  items; answered questions get incorporated into document body
- **Clarification placement**: Right before writing the MD file (after all
  RLM/claude-mem analysis completes)
- **Additional fix**: the task list's output format must match `/coding:plan:tasks`
- **No code locations in PRDs** (stories 4–5): chosen after an independent
  review — a research pass against published spec-driven workflows and an
  internal pass against this codebase. Both found that dropping code
  citations without relocating the evidence leaves `[verified]` uncheckable,
  so the evidence moves to a separate file instead of being deleted. The
  rule is "no code locations", not "no identifiers".

## Out of Scope

What we explicitly won't do in this iteration:
- Applying to non-planning commands (develop, review, git commands unchanged)
- Rewriting existing PRDs that cite code; they follow the new rule when next
  amended
- Changing how the verify agent records proof for its own claims (a separate
  feature)

## Success Metrics

**How we'll measure success**:
1. **Completion rate**: 100% of PRD/tech-design/tasks docs created with no
unresolved "Open Questions"
2. **Iteration reduction**: <10% of documents require revision for missing
clarifications
3. **User satisfaction**: Qualitative feedback that planning is clearer
4. **Replayable PRDs**: new and amended PRDs contain 0 file paths or line
numbers, and 100% of their `[verified]` claims have an evidence entry

## References

### From History (Claude-Mem)

- Stories 1–3: first iteration, no past similar work
- Stories 4–5: the source-citation rule was added to the PRD and
  tech-design commands during the README onboarding work, without a PRD of
  its own; this amendment is its first record in the docs tree
- Related: the verify agent's proof-table work (its evidence fields may
  inform the evidence file's format); the doc-tree pipeline (its automated
  citation check)

---

**Next Steps**:
1. Review and approve the amendment
2. Update the tech-design for stories 4–5
3. Update the task list for stories 4–5
