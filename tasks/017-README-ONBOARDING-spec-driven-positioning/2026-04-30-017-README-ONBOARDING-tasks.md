# 017-README-ONBOARDING - Task List

PRD and tech-design in this folder. The README opens with a TL;DR,
install, comparison and "Why this exists"; reference material sits in
`docs/REFERENCE.md`; evidence in `docs/WHY.md`.

## Facts to keep

- Every comparison-table cell has a source with a quote, kept in
  `comparison-data.md` in this folder; the README table has none inline.
- Every claim in `docs/WHY.md` has an entry in its Sources list.
- Both README diagrams are made by hand in Claude Design (no API) from
  the committed prompts `assets/diagrams/*.prompt.md`; edit the prompt
  first, then regenerate.
- `baseline-headings.txt` is the pre-rewrite heading list used for the
  no-deletion audit.

## Done (2026-04-30 to 06-07)

- [X] 1.0 `docs/WHY.md` evidence dossier.
- [X] 2.0 Sourced comparison data.
- [X] 3.0 New README top: TL;DR, install, comparison, "Why this exists".
- [X] 4.0 Old reference content kept under one section (since moved to
  `docs/REFERENCE.md`).
- [X] 5.0 Architecture and workflow diagrams with their prompts.
- [X] 6.1, 6.3-6.6 No content lost; size and content checks passed.
  Merged as PR #12.

## Open

- [ ] 6.2 On GitHub at 1080p, the TL;DR, install and differentiator are
  visible without scrolling. [verify: manual-run-user]
- [ ] 6.7 A developer new to the project installs and runs
  `/embo:start` from the README in 5 minutes or less; record friction
  points. [verify: manual-run-user]
