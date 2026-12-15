# 001-PRD-QUESTIONS - Claim Evidence

**PRD**: [001-PRD-QUESTIONS-prd.md](2026-02-06-001-PRD-QUESTIONS-prd.md)

| ID | Claim | Check | Source | Date | Result |
|---|---|---|---|---|---|
| C-1 | Planning commands ask clarifying questions before writing | read the mandatory question steps | `plugin/commands/prd.md:99`, `plugin/commands/tech-design.md:130`, `plugin/commands/tasks.md:87` | 2026-11-23 | holds |
| C-2 | The PRD command requires a file-and-line source per claim and lists code files; the tech-design re-runs those sources | read the template and the re-check step | `plugin/commands/prd.md:232`, `plugin/commands/prd.md:321`, `plugin/commands/tech-design.md:49` | 2026-11-23 | holds |
| C-3 | The doc-tree citation check exists but no run executes it | read the function; grep `plugin/commands`, `plugin/agents`, `plugin/workflows`, `plugin/lib/doctree-lib.sh` for `doctree_gate_` and the function name — only the definition and `plugin/lib/doctree-lib.test.sh:496` call it | `plugin/lib/doctree-lib.sh:253` | 2026-11-23 | holds |
