---
description: >
  Initialize the embo system for a repository: index the codebase with
  RLM and verify claude-mem is available. Run once per project.
---

# Initialize embo Hybrid System

Bootstrap both RLM file indexing and claude-mem semantic memory for a project. This is the foundation for quality-first development workflow.

## When to Use

- **First time** working on a project with dev commands
- **Migrating** from `dev/*` or `coding/*` workflows
- **Re-indexing** after major repository changes
- **New team member** onboarding

## Process

### Step 0: Load Profile

Use the profile already loaded this session (from `/embo:start`). If
it is not in context, run `embo-profile show`. Skip RLM init steps
below if `tools.rlm` is `false`. (claude-mem is always on.)

### Step 1: Verify Prerequisites

Check that both systems are available (skip checks for disabled tools):
```bash
# Check RLM
rlm_repl --help

# Check claude-mem (via search tool availability)
# MCP tools should be accessible
```

### Step 2: Determine Project Name

```bash
# From git
project_name=$(basename $(git rev-parse --show-toplevel 2>/dev/null) || basename $(pwd))

# Ask user to confirm
```

**Ask user**: "Project name detected as `<project_name>`. Use this? (yes/no/custom)"

### Step 3: Initialize RLM

```bash
rlm_repl init-repo .
```

This will:
- Auto-discover any `.rlmignore` (cwd → ancestors → repo root)
- Discover all files (git-aware)
- Detect languages (50+ types)
- Identify binary files
- Calculate metadata
- Store in `.claude/rlm_state/state.pkl`

If the repo has a large vendor tree (e.g. `html/`, `node_modules/`)
and no `.rlmignore` exists, suggest one before running — or pass
`--exclude 'html/**'` for a one-off run. Other flags:
`--include` (allowlist), `--exclude-from FILE`, `--no-rlmignore`.

**Capture output**:
- Total files indexed
- Repository size
- Primary languages
- Per-pattern filter counts (only shown when filters were applied)
- State file location

### Step 4: Bootstrap Claude-Mem

**4a. Scan for existing documentation**:
```bash
# Find key documentation files
- CLAUDE.md (project instructions)
- README.md (project overview)
- /tasks/ directory (PRDs, designs, tasks, reviews)
- Package files (package.json, go.mod, etc.)
```

**4b. Index project overview**:

If README.md or CLAUDE.md exist, read them with the Read tool.
The PostToolUse hook captures each read as a claude-mem observation automatically.

Then print a structured summary to the conversation:

```
[PROJECT: {project_name}]

# Project Overview
{key points from readme_content}
{key points from claude_md_content}

## RLM Index Summary
- Total files: {rlm_total_files}
- Repository size: {rlm_size_mb} MB
- Primary languages: {rlm_top_languages}
- Indexed at: {timestamp}
```

**4c. Index RLM analysis as baseline**:

Print the RLM codebase analysis to the conversation. Extract and
format these data points:

```
[PROJECT: {project_name}]
[ANALYZER: RLM]

# Codebase Analysis - Initial Snapshot

## Repository Statistics
- **Total files**: {total_files}
- **Repository size**: {size_mb} MB
- **Languages detected**: {num_languages}

## Language Distribution
{language_breakdown}

## File Categories
- Source code files: {source_count}
- Test files: {test_count}
- Configuration files: {config_count}
- Documentation files: {doc_count}

## Key Directories
{directory_structure}
```

**4d. Catalogue the tasks directory** (if it exists):

Collect structure only — never task-doc content: the tree can be
arbitrarily large, and each task's docs are read later, per selected
task, by the workflow commands (`/embo:start` scout digest,
`/embo:prd`, `/embo:impl`). Gather:

- counts by doc type (prd / tech-design / tasks / seed / other) from
  file NAMES via the Glob tool — no reads;
- the most recently modified task folders: `ls -t tasks/` — names only.

Print these under the `[PROJECT: {project_name}]` block; that printed
summary is the claude-mem baseline for the task tree.

**4e. Index configuration files**:

If package.json, go.mod, Makefile, or similar exist:
Read the file — the PostToolUse hook captures it automatically.

### Step 5: Verify Integration

```bash
# Check RLM status
rlm_repl status

# Check claude-mem observations
mcp__plugin_claude-mem_mcp-search__search(
  query="project overview codebase analysis",
  project=project_name,
  limit=5
)
```

### Step 5b: Offer the Privacy Hooks

embo can install two git hooks (`pre-commit`, `pre-push`) that check
every commit and push against the repository's privacy policy — also
for commits and pushes made from the user's own terminal. Nothing is
installed without the user's explicit choice.

0. Report the repository's privacy state in one line — policy present
   or not, the push remote's live visibility and fork status (a fork of
   a public repository is flagged: it cannot become private), and hook
   state — and show that line to the user as is:
   ```bash
   embo-privacy report
   ```
   With no policy this says so and nothing is blocked; never write a
   policy unless the user asks for one.
1. Check the current state:
   ```bash
   embo-privacy hook-state
   ```
   - `installed` → report "privacy hooks installed" and skip this step.
   - `outside` → the hooks folder is set by `core.hooksPath` to a place
     embo does not write to (inside the working tree, or shared by
     other repositories). Report that and skip; do not install.
   - `missing` or `changed` → continue.
2. Show the user exactly what will be added: the folder from
   `git rev-parse --git-path hooks`, and the three files `pre-commit`,
   `pre-push` and `embo-privacy-policy-lib.sh` (a copy of the checker).
   If a `pre-commit` or `pre-push` hook already exists there, say that
   it is kept, renamed `<hook>.before-embo`, and runs first.
3. Ask with `AskUserQuestion` (exclusive): **Install the privacy hooks**
   / **Skip**. Each option states what happens.
4. On install, run `embo-privacy install-hooks`, then
   `embo-privacy hook-state` — it must print `installed`. Any other
   output is a failed install: report it.
5. On skip, tell the user plainly: commits and pushes made by the agent
   are still checked, but pushes from their own terminal are unchecked
   until the hooks are installed.

### Step 6: Generate Summary Report

When rendering, prefix each status line with ✅ (done) or ❌ (failed /
skipped). The marks are added at render time — they are kept out of
the template to save tokens.

```markdown
# embo Initialization Complete

**Project**: {project_name}

## RLM Indexing
- **Files indexed**: {total_files:,}
- **Repository size**: {size_mb:.1f} MB
- **Primary languages**:
  • {lang1}: {count1} files ({pct1:.1f}%)
  • {lang2}: {count2} files ({pct2:.1f}%)
  • {lang3}: {count3} files ({pct3:.1f}%)
- **State saved**: .claude/rlm_state/state.pkl

Include any filter summary lines from the `init-repo` stdout
verbatim, if present.

## Claude-Mem Bootstrap
- **Project overview**: Indexed
- **Codebase analysis**: Indexed
- **PRDs**: {prd_count} catalogued
- **Tech designs**: {design_count} catalogued
- **Task lists**: {tasks_count} catalogued
- **Reviews**: {review_count} catalogued
- **Configuration**: Indexed
- **Total observations**: {total_obs}

## Integration Status
- Privacy hooks: {installed | skipped by user | not installable: reason}
- RLM ↔ Claude-Mem: Connected
- Cross-references: Created
- Project tagged: "{project_name}"

## Next Steps

**Start your first session**:
```
/embo:start
```

**Or create a new feature**:
```
/embo:prd
```

**Or search existing work**:
```
Search: "authentication" or "database schema" or "API design"
(Claude-mem will find it)
```

## Notes
- **One-time operation**: Only run this on first setup
- **Idempotent**: Safe to re-run if needed (will update observations)
- **Fast**: Indexing took ~{duration}s
- **Automatic from now on**: Future work auto-captured by hooks
```

## Important Notes

1. **Selective Indexing**:
   - Only index documentation and metadata
   - DO NOT index entire source code files into claude-mem
   - RLM handles code analysis on-demand

2. **Git Ignore**:
   - Ensure `.claude/rlm_state/` is in `.gitignore`
   - Check if already present, add if missing

3. **Confirmation**:
   - Show user what will be indexed
   - Wait for explicit "go" before proceeding
   - Allow user to skip sections

4. **Error Handling**:
   - If RLM init fails: report error, suggest fixes
   - If claude-mem unavailable: warn but continue with RLM only
   - If no documentation found: that's OK, index RLM baseline only

## Final Instructions

1. Verify both RLM and claude-mem prerequisites
2. Ask user to confirm project name
3. Initialize RLM (always)
4. Bootstrap claude-mem (if available)
5. Offer the privacy hooks (Step 5b); install only on the user's choice
6. Cross-link systems
7. Report comprehensive summary
8. DO NOT start implementing anything
9. DO NOT read source code files or task-doc contents — RLM indexes
   code; task docs are read per selected task by later commands
10. Suggest `/embo:start` as next step
