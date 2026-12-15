# 001-PRD-QUESTIONS - Task List

## Relevant Files
- [plugin/commands/prd.md](plugin/commands/prd.md)
  :: PRD command - add mandatory clarification step
- [plugin/commands/tech-design.md](plugin/commands/tech-design.md)
  :: Tech-design command - add mandatory clarification step
- [plugin/commands/tasks.md](plugin/commands/tasks.md)
  :: Tasks command - complete rewrite to match coding format
- `plugin/commands/prd.md` :: stories 4–5 - template, Step 5.5, wording
- `plugin/commands/tech-design.md` :: story 5 - Step 1.5, heading, Step 6.5
- `plugin/lib/doctree-lib.sh` / `doctree-lib.test.sh` :: story 4 - checks
- `plugin/bin/embo-doccheck` (new) / `embo-doccheck.test.sh` (new) ::
  story 4 - shared checker
- `README.md` :: stories 4–5 - wording

## Tasks
- [x] 1.0 **User Story:** As a developer, I want the tasks command output
  format to match `/coding:plan:tasks` so that task lists are structured and
  actionable [6/6]
  - [x] 1.1 Rewrite tasks.md with structured output format (user stories,
    numbered subtasks, checkboxes, progress tracking)
  - [x] 1.2 Add Relevant Files section template
  - [x] 1.3 Add TDD Planning Guidelines section
  - [x] 1.4 Add two-phase generation (parent tasks → "Go" → subtasks)
  - [x] 1.5 Add Step 4: Resolve Scope Uncertainties (MANDATORY) with
    AskUserQuestion
  - [x] 1.6 Add KISS principle and junior developer target audience
- [x] 2.0 **User Story:** As a developer creating a PRD, I want Claude to ask
  me clarifying questions before writing the document so that the PRD is
  complete from the start [4/4]
  - [x] 2.1 Insert Step 4: Ask Clarifying Questions (MANDATORY) with
    AskUserQuestion examples (product + RLM-informed technical questions)
  - [x] 2.2 Add "All clear, proceed" skip option
  - [x] 2.3 Remove "Open Questions" section from PRD template
  - [x] 2.4 Update Final Instructions and renumber steps (5-8)
- [x] 3.0 **User Story:** As a developer creating a tech design, I want Claude
  to ask me about architecture trade-offs before writing the document so that
  the design reflects actual decisions [4/4]
  - [x] 3.1 Insert Step 5: Ask Technical Clarifying Questions (MANDATORY) with
    AskUserQuestion examples (architecture + RLM-informed pattern questions)
  - [x] 3.2 Add "All clear, proceed" skip option
  - [x] 3.3 Remove "Open Questions" section from tech-design template
  - [x] 3.4 Update Final Instructions and renumber steps (6-8)
- [ ] 4.0 **User Story:** As a developer relying on a PRD's claims, I want
  a command that checks PRDs and evidence files mechanically, so that the
  rules cannot be skipped by a model that forgets them [0/4]
  - [ ] 4.1 Add `claims` and `prd-clean` check functions to
    `plugin/lib/doctree-lib.sh`, with good and seeded-bad fixtures in
    `plugin/lib/doctree-lib.test.sh` (write the failing tests first)
    [verify: auto-test]
  - [ ] 4.2 Add the `plugin/bin/embo-doccheck` wrapper with modes
    `prd-clean`, `claims`, `citations`; exit code is the verdict
    [verify: auto-test]
  - [ ] 4.3 Add `plugin/bin/embo-doccheck.test.sh` covering each mode's
    exit code and failure output [verify: auto-test]
  - [ ] 4.4 Document `embo-doccheck` in the README and in CLAUDE.md's file
    structure [verify: code-only]
- [ ] 5.0 **User Story:** As a developer reading or replaying a PRD, I want
  `/embo:prd` to write product-level claims with an evidence file, and
  `/embo:tech-design` to re-check them, so that PRDs stay replayable and no
  claim is marked verified without a check [0/8]
  - [ ] 5.1 `plugin/commands/prd.md`: rewrite the template — tagged
    "Current State", FR "Dependencies", "Constraints" with baselines,
    feasibility as "Out of Scope", remove "From Codebase" (E4)
    [verify: code-only]
  - [ ] 5.2 `plugin/commands/prd.md`: rewrite Step 5.5 to write evidence
    rows and run `embo-doccheck prd-clean` and `claims`; extend Step 5.6 to
    the evidence file; reword Step 3, description, Step 7, Important Notes
    and Example Output (E4) [verify: code-only]
  - [ ] 5.3 `plugin/commands/tech-design.md`: rewrite Step 1.5 as "Verify
    PRD Claims" with the loop-back rule and the legacy `verified via` path;
    rename the template heading; extend Step 6.5 (E5) [verify: code-only]
  - [ ] 5.4 Reword the `/embo:prd` line in `README.md` (E6)
    [verify: code-only]
  - [ ] 5.5 Run `/embo:prd` on a sample feature: the PRD has no paths or
    line numbers, the evidence file exists, both checks pass
    [verify: manual-run-claude]
  - [ ] 5.6 Seed a `false` evidence row and run `/embo:tech-design`: it
    stops and points back to the PRD [verify: manual-run-claude]
  - [ ] 5.7 Run `/embo:tech-design` on an existing PRD with `verified via`
    claims: they are still re-checked [verify: manual-run-claude]
  - [ ] 5.8 `plugin/commands/start.md` RULE:FOLD-FIRST: state that a
    decision is recorded in every existing PRD whose feature it changes,
    not in one covering doc (a change to the planning commands and to the
    doc-tree gates was first offered as a single-PRD choice)
    [verify: code-only]
