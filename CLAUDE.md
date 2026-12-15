# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This Repository Is

embo is a **Claude Code plugin** that combines:
- **RLM**: Analyzes large codebases via persistent Python REPL
- **Claude-Mem** (MANDATORY): Semantic memory of past decisions
- **19 Commands**: Complete development workflow (`/embo:*`, incl.
  `/embo:research:examine` / `/embo:research:verify` and the
  experimental `/embo:visual-impl` design-to-code loop)
- **Test Subagents**: Isolated testing agents invoked via Task tool
  (shipped separately — see task 033)

Users install via `/plugin install embo@embo` (a manual `~/.claude/`
install is documented as a fallback). All shipped components live
under `plugin/`; the manifests are `.claude-plugin/marketplace.json`
(repo root) and `plugin/.claude-plugin/plugin.json`.

## Core Idea — Accelerate

embo exists to make development faster than the developer working
alone. Every command, rule, hook and question is judged by that: if it
costs the developer more time or attention than it saves, it is a
defect. A question to the developer is the most expensive thing embo
does; it is justified only when the work cannot go on without the
answer. Enforcement (below) serves this purpose: a mechanism that adds
friction to normal work needs a strong case.

## Core Design Principle — Enforce, Don't Ask

A behavioral rule that exists only as prose the model is asked to
follow is unreliable and will eventually be violated — under load the
model stops looking, guesses, and reverts to its defaults. **The goal
of embo is to convert every such rule into an external, deterministic
enforcement mechanism** — a hook, a test, a bin wrapper, a captured
observation — that makes the correct behavior happen, or makes the
wrong behavior fail loudly, regardless of whether the model remembers
to comply.

The task tree is this principle applied: docs-first *guard* (010),
test-integrity (013), the behavioral-reminder and approval hooks
(015/026/027/030), the protected-branch guard (055), mechanical
correction capture (041), the deterministic `/embo:improve` flow (042),
per-rule conclusion checklists with Stop-hook measurement and the
closing-choice Stop hook (047). Each replaces a "please remember to…"
with a mechanism. Rule-salience (039) designed a `validate-askuser.sh`
PreToolUse hook; it is not built.

**Rule compliance mechanism (task 047):** `behavioral-reminder.sh`
extracts every `<!-- CHECKLIST:<RULE> -->` block from `start.md` at
runtime and injects them verbatim into context unconditionally — no
keyword gating. Each checklist requires the model to emit a one-line
artifact before the governed action. (Task 046 explored a CLASS 1/CLASS 2
regex harness for this and was cut before shipping — see
`tasks/046-*/SUPERSEDED.md`; task 047 is the shipped enforcement path.)

Two consequences, both load-bearing:

1. **A rule the maintainer must state more than once is evidence of a
   missing mechanism.** The correct response to a repeated correction is
   not more prose — it is to build the hook/test/wrapper that enforces
   it. Adding another sentence to a rules file that the model already
   ignored is not a fix.
2. **embo is built by the same agent that uses it (dogfooding), so the
   agent's own violations are the backlog.** When Claude breaks a rule
   while working in this repo, that break is the specification for the
   next enforcement mechanism — capture it as a task, do not just
   apologize and promise.

## Architecture

### Three Components

1. **RLM REPL** (`.claude/rlm_scripts/rlm_repl.py`)
   - Pure Python stdlib, no dependencies
   - Indexes repositories: `python3 rlm_repl.py init-repo .`
   - Stores state in `.claude/rlm_state/state.pkl`
   - Detects 50+ languages via `LANGUAGE_MAP` (line 60-130)

2. **RLM Subagent** (`.claude/agents/rlm-subcall.md`)
   - Haiku-powered chunk analysis
   - Returns JSON with patterns/dependencies/symbols

3. **Test Subagents** (`.claude/agents/test-*.md`)
   - Five specialized agents invoked via `Task` tool during `/impl`
   - **test-backend** (Haiku): writes & runs unit/integration tests, auto-detects
     pytest/vitest/jest/go/cargo/phpunit
   - **test-review** (Sonnet): adversarial gap analysis — finds untested state
     transitions, auth boundaries, error paths. Reads code only, writes nothing.
   - **test-e2e-planner** (Sonnet): explores live app via Playwright MCP, produces
     markdown test plan. Forked from `microsoft/playwright`.
   - **test-e2e-generator** (Sonnet): converts plan to `.spec.ts` files, verifies
     selectors live. Forked from `microsoft/playwright`.
   - **test-e2e-healer** (Sonnet): debugs failing tests, patches selectors/timing/
     data, marks environmental blockers with `test.fixme()`. Forked from
     `microsoft/playwright`.
   - All agents use YAML input/output contracts and degrade gracefully without
     claude-mem or RLM

4. **Commands** (`plugin/commands/`)
   - 22 commands: 20 flat (`/embo:<name>`) + `research/` subdir
     (`/embo:research:examine`, `/embo:research:verify`). The flat set
     includes `/embo:enable-corrections` and
     `/embo:disable-corrections` (opt-in correction capture, task 041),
     `/embo:doctree` (build a feature's doc tree with spawned agents,
     task 068), and `/embo:privacy-scan` (manual leak search over
     existing history, task 018).
   - Each integrates RLM + claude-mem via Bash and MCP tools
   - Commands invoke RLM as a bare `rlm_repl` (the `plugin/bin/`
     wrapper) — never inline `${CLAUDE_PLUGIN_ROOT}/...rlm_repl.py`,
     which triggers a Claude Code approval prompt (the expansion-
     obfuscation classifier fires on brace+quote patterns; the bare
     wrapper avoids this and matches a simple `Bash(rlm_repl *)` rule)

### Installation Flow

```text
# Inside Claude Code (recommended):
/plugin marketplace add povesma/embo
/plugin install embo@embo
```

Manual (no-plugin) fallback copies `plugin/*` into `~/.claude/` —
see README §macOS / Linux Installation.

## Claude-Mem Integration (MANDATORY)

Commands use MCP tools (requires plugin):
- `mcp__plugin_claude-mem_mcp-search__search`
- `mcp__plugin_claude-mem_mcp-search__get_observations`

Observations are written by claude-mem's automatic observer, not by a
manual command call. Commands should **fail with clear error** if
claude-mem unavailable.

### Runtime: stay on worker tools (do not migrate to server-beta yet)

These commands target the **worker** runtime (`CLAUDE_MEM_RUNTIME=worker`)
and use `search` / `get_observations`. As of the
2026-06-07 plugin update, claude-mem also exposes a `server-beta`
runtime with a REST backend (`/v1/*`) and a new tool family
(`observation_search`, `observation_context`, `observation_add`,
`memory_*`). Those tools are **beta and refuse to run under the worker
runtime**, so the commands intentionally stay on the worker tools to
avoid building against a moving target.

**Migration trigger:** when server-beta leaves beta (GA), open a task to
switch the commands. Tool mapping for that migration:
`search` → `observation_search`, the `search` + `get_observations`
two-step → `observation_context` (single call), `save_memory` →
`observation_add` / `memory_add`. The statusline (`cmem_segment` in
`.claude/statusline.sh`) also moves from `/api/observations` to the
`/v1/*` endpoint. Server-beta enables centralized, `projectId`-scoped
memory shared across developers and agents.

## Development

### Test RLM REPL
```bash
python3 ~/.claude/rlm_scripts/rlm_repl.py --help
python3 ~/.claude/rlm_scripts/rlm_repl.py init-repo .
python3 ~/.claude/rlm_scripts/rlm_repl.py status
```

### Run RLM code inline

`rlm_repl exec` requires `-c <code>`. Heredocs (`<<'PY'`) are not
supported. For multi-line scripts, write to a temp file first:

```bash
# write probe to tmp/rlm-probe.py, then:
rlm_repl exec -c "$(cat tmp/rlm-probe.py)"
```

### Modify Commands
Edit `plugin/commands/<name>.md` directly.

**Picking up local edits (dogfood, directory-source install).** What it
takes to activate an edit depends on the component (per Claude Code
docs, verified 2026-08-13):

| Edited | Activates on |
|---|---|
| Command / skill `.md` | next prompt, no reload |
| Agent, hook, `bin/` wrapper, plugin `description` | `/reload-plugins` (same session, no restart) |

`/plugin marketplace update` targets git/URL sources; a directory
source is meant to read from disk, so `/reload-plugins` is the operative
step. **Caveat:** we have observed a stale `~/.claude/plugins/cache/
embo/embo/<version>/` copy shadowing the working tree despite the
directory source (see claude-mem obs #34749). If a change does not take
effect after `/reload-plugins`, check that cache directory — it may need
a full `/plugin marketplace update embo` or a restart to resync.

**Dogfood setup.** To develop against this working copy instead of
GitHub, install from the local directory (README Step 1 tip:
`/plugin marketplace add /path/to/embo`). To switch back to the
published source: `/plugin marketplace remove embo` then
`/plugin marketplace add povesma/embo` + `/plugin install embo@embo`.

**Current dogfood setup (2026-11-25).** The installed embo reads the
`feat-068-start-ux-token-efficiency` worktree, which has the
`dogfood/0.4-integration` branch checked out: 0.4.0 plus the start-up
work, task-list shortening, the closing-choice check and the commit and
push privacy checks (task 018), merged. Feature
branches stay separate for pull requests; new work lands on its feature
branch first, then is merged here. Switching the installed copy to a
plain feature branch drops whatever that branch lacks (the two-row
status line is not in 0.4.0).

**Testing a branch's plugin from the terminal.** The same switch runs
from the shell, so the agent can do it without the `/plugin` menu. From
the repo root, with the branch checked out in a worktree:

```bash
claude plugin marketplace remove embo
claude plugin marketplace add ./.claude/worktrees/<worktree-folder>
claude plugin install embo@embo
claude plugin list
```

`claude plugin list` must show embo "Read from" that worktree's
`plugin/` folder; if it does not, the switch did not happen. A running
session keeps the old copy, commands included, until `/reload-plugins`
(verified: it reports "re-read from its folder" and the conversation
stays) or a new session. Removing the marketplace also
uninstalls embo and deletes its saved plugin data. Switch back the same
way with the previous folder (check which one with
`claude plugin marketplace list` before switching). For a one-off
headless run, `claude -p ... --plugin-dir ./.claude/worktrees/<folder>/plugin`
loads the branch's copy for that run only and changes nothing installed.

### Add Language Support
Edit `rlm_repl.py` → `LANGUAGE_MAP` dict.

## File Structure

```
.claude-plugin/marketplace.json  # marketplace entry, source: ./plugin
plugin/                          # THE PLUGIN ROOT (${CLAUDE_PLUGIN_ROOT})
├── .claude-plugin/plugin.json   # manifest (name:"embo")
├── bin/                         # PATH wrappers (bare commands, no ${...})
│   ├── rlm_repl                 # → runs rlm_scripts/rlm_repl.py
│   ├── embo-deliver             # one-shot stage+commit+push+(PR/merge);
│   │                              # `release` mode adds tag+GitHub Release
│   │                              # (tasks 038, 043)
│   ├── embo-deliver-privacy.test.sh # privacy gates inside embo-deliver (task 018)
│   ├── embo-corrections         # /embo:improve list-pending/write/mode (task 042)
│   ├── embo-privacy             # privacy checker entry points: report,
│   │                              # install-hooks, hook-state, check-commit,
│   │                              # check-push, fix-gitignore, scan-history
│   │                              # (task 018)
│   ├── embo-next                # ranks open tasks for every "what next"
│   │                              # menu; records picks for /embo:wrapup
│   │                              # (task 072)
│   └── embo-profile             # profile show/get/set/reset/list — pre-approved
│                                  # profile access, no file-read gate (task 053)
├── githooks/                    # pre-commit, pre-push templates installed by
│                                  # /embo:init with a copy of the privacy lib;
│                                  # fail closed (task 018)
├── agents/
│   ├── rlm-subcall.md           # RLM chunk analysis subagent (Haiku)
│   ├── session-scout.md         # /embo:start task-discovery digest
│   │                              # (Haiku; keeps task-file bulk out of
│   │                              # the main context)
│   ├── examine-advisor.md       # /embo:research:examine agent
│   ├── approach-validator.md    # /embo:research:verify agent
│   ├── doctree-phase.md         # /embo:doctree parameterized phase runner
│   │                              # (PRD/tech-design/tasks; task 068)
│   └── visual-qa-reviewer.md    # /embo:visual-impl judge (experimental)
├── commands/                    # 22 commands; research/ → nested ns
│   ├── privacy-scan.md          # manual leak search over existing history
│   ├── doctree.md               # build a feature's doc tree with agents
│   │                              # (entry command + fallback; task 068)
│   ├── visual-impl.md           # design-to-code loop (experimental)
│   ├── enable-corrections.md    # opt-in correction capture (task 041)
│   ├── disable-corrections.md   # reverse enable-corrections
│   └── research/                # examine.md, verify.md
├── workflows/                   # Dynamic Workflow scripts (auto-discovered)
│   ├── doctree.js               # doc-tree orchestration: phase sequence,
│   │                              # round/budget counters, inlined AMEND
│   │                              # validator (task 068)
│   └── doctree.test.js          # node parity test (validator vs fixtures,
│                                  # counters, no-Date/import/fs scan)
├── claude-mem/                  # claude-mem integration helpers
│   ├── code-embo.build.jq       # jq: add `correction` type to code mode
│   ├── corrections-lib.sh       # sourceable enable/disable/curation/
│   │                              # list-pending/mode fns
│   └── corrections-lib.test.sh  # fixture tests for corrections-lib.sh
├── lib/                         # shared sourceable functions
│   ├── branch-task-lib.sh       # branch↔task match rule + task
│   │                              # derivation; one definition sourced
│   │                              # by bin/embo-deliver and
│   │                              # hooks/branch-task-check.sh
│   ├── doctree-lib.sh           # /embo:doctree pure functions: model/path
│   │                              # resolution, escalation, the six gates,
│   │                              # AMEND validator, revert, resume (task 068)
│   ├── doctree-lib.test.sh      # fixture tests for doctree-lib.sh
│   ├── doctree-amend-fixtures.json # parity fixtures shared by the shell
│   │                              # and JS AMEND validators (task 068)
│   ├── git-command-lib.sh       # git command reader: gcl_push_info,
│   │                              # gcl_push_targets, mutations, writes
│   └── privacy-policy-lib.sh    # privacy policy + commit/push/history
│                                  # checks shared by the git hooks,
│                                  # privacy-guard.sh and embo-deliver
│                                  # (+ .test.sh; task 018)
├── profiles/                    # default.yaml (canonical fallback) +
│                                  # quality/fast/minimal/research.yaml
│                                  # (each carries a doctree: block)
├── hooks/
│   ├── hooks.json               # registers the event handlers
│   ├── context-guard.sh         # Context window warning hook
│   ├── behavioral-reminder.sh   # Behavioral rule reminder hook
│   ├── subagent-rules.sh        # SubagentStart: filtered judgment-rule
│   │                              # injection into every spawned subagent
│   ├── branch-task-check.sh     # SessionStart: warns when the branch
│   │                              # does not match the task the
│   │                              # uncommitted changes belong to
│   ├── approve-compound.sh      # Auto-approve compound Bash + rewrite
│   ├── privacy-guard.sh         # PreToolUse/Bash: privacy check of agent
│   │                              # commits, pushes, gh publishing; refuses
│   │                              # bypasses; fails open (task 018)
│   ├── embo-capture.sh          # Output capture wrapper (helper, not
│   │                              # a registered hook)
│   └── fix-hooks.sh             # migration doctor (+ tests for each)
├── rlm_scripts/rlm_repl.py      # REPL (.rlmignore + --exclude/...)
└── statusline.sh                # Status line (manual install only)

# repo-level (NOT shipped in the plugin):
.claude/                         # the repo's OWN dogfood config + rlm_state
commands-archive/dev/            # deprecated tree (reference only)
README.md  TROUBLESHOOTING.md    # user docs
```

Note: the 5 test subagents (`test-backend`, `test-review`,
`test-e2e-*`) are documented but ship separately — task 033.

## Documentation Rules

- **Manual steps required alongside automation**: Any install script or automation must be accompanied by equivalent manual steps in the docs. If the script fails, the user must be able to complete the task by hand.

## Tool Usage

**Do not check tool availability, versions, or system configuration before using a tool.** Just use it. If it fails, stop and report the error loudly — do not preemptively probe with `--version`, existence checks, or preflight commands.

**Use `jq` for JSON.** No Python, no `grep` — `jq`.

## Verify Against the Current Source, Not Memory

**Refresh state from its authoritative source before analyzing it — in
the same turn.** Memory and a local checkout are both stale snapshots.
`git fetch` the ref before diffing or judging a branch; re-read a file
before reporting on it; check docs/Context7 for external facts. If you
can't refresh, say so and mark the answer provisional.

## Key Constraints

- **No dependencies**: REPL uses stdlib only
- **Claude-mem required**: Not optional
- **Local state**: `.claude/rlm_state/` never committed (in `.gitignore`)
- **Quality over speed**: Commands intentionally thorough
- **CLAUDE.md is NOT a deliverable**: This file is for developing this
  repo only. Users have their own CLAUDE.md. All behavioral rules for
  the workflow must live in the command files we ship
  (`plugin/commands/`), not here.
- **No internal task references in user- or Claude-facing files**:
  command and agent bodies (`plugin/commands/*.md`, `plugin/agents/*.md`),
  README, and anything else loaded into Claude's context or shown to the
  user MUST NOT reference `tasks/` paths or task numbers — those pointers
  are meaningless outside this repo. State the rationale in plain terms
  ("workaround for X") instead. Hook scripts, bin wrappers, test scripts,
  and runtime JS header comments are exempt.

## Emoji Usage

Minimize emoji in all files. Only use them when they meaningfully aid
comprehension (e.g., status indicators in output, warning symbols).
Never add emoji to section headings, commit messages, or prose unless
the surrounding context already uses them extensively and consistency
requires it.

## Commit Messages

Conventional style takes priority. Goal: enough to find the right
commit later — what and (if non-obvious) why. Add a body only when
the diff doesn't answer *why*; never restate the diff. A one-line
commit is fine when the subject is enough.

Write the message to this bar — a stranger with no context reads
`git log` and understands what changed:

- **State the resulting change**, the same "result, not journey" way as
  CHANGELOG Entries below: describe what the code or version now is or
  does. The trigger that led to the commit (a test passing, a review, a
  verification) is not part of it.
- **Name the capability in plain words, not an internal label.** Write
  what the thing does ("a command that builds a Figma design as code and
  checks it matches"), so the subject stands alone for a reader who has
  never seen the feature name.
- **The subject stands on its own; the body says what the commit
  contains.** When a commit bundles several files or concerns, the body
  lists them so the reader learns the contents without opening the diff.
- **Readable outside this session**: spell out any reference in full
  rather than using session-local shorthand.

## CHANGELOG Entries

The CHANGELOG describes **the state of the released version**, for a
user. **Every release gets an entry** — the entry records why the
version exists.

- **Describe what the version does.** State the behavior a user gets in
  the released version; the before-state is not the user's concern.
- **A fix still gets a `Fixed` entry**, phrased as the capability the
  user has ("X handles Y correctly").
- **Behavior, not mechanism.** Describe what the feature does for the
  user; keep internals (which API or library the code calls, and how
  the check is computed) out unless that detail is itself the
  user-facing change.
- **One or two lines per change. A whole release fits on a screen.**
  A reader who sees a wall of text does not start reading, so a long
  entry communicates less than a short one. No thresholds, no library
  or syscall names, no list of the cases a check skips — those belong
  in the docs tree. If an entry needs a second sentence to be
  understood, the first sentence is describing the mechanism.
  Rewriting for clarity must make an entry shorter; when it grows,
  that is the signal to cut, not to keep explaining.

## Safety Rules

**STRICTLY FORBIDDEN** to run any command that can lead to loss of work or
data without first explaining the intent and getting explicit user approval.
This includes but is not limited to:

- `git reset` (any form)
- `git stash` / `git stash pop` / `git stash drop`
- `git clean`
- `git rm`
- `git branch -D` (force delete)
- `git push --force`
- `rm` / `rm -rf`
- Any command with flags like `-f`, `--force`, `--hard` that bypass safety checks

**Protocol**: State what you intend to do and why, then wait for the user to
explicitly approve before running the command.

**Protected branches**: never push directly to `main`/`master`; branch and
open a PR. Enforcement is a `permissions.deny` rule in the repo-tracked
`.claude/settings.json` (`Bash(git push origin main *)` and the
`master` equivalent), which the `approve-compound.sh` hook turns into a
hard deny at the point of the push. The deny rule must use the space-star
shape (`cmd *`), not a glued glob (`cmd*`) — the latter silently fails to
match. It covers only the literal `git push origin <branch>` form — a bare
`git push`, a `HEAD:main` refspec, or a flag before the remote
(`git push --force origin main`) are NOT caught — so it is a stopgap, not
a complete branch guard. The fuller enforcement is the
`main-branch-guard.sh` PreToolUse hook: it refuses edits and history
mutations while a protected branch is checked out and refuses pushes that
target a protected ref (implicit, `HEAD:main`, `--all`, refspecs), per
the profile's `protected_branch_mode`. It is still best-effort — Bash is
Turing-complete, so wrapped or scripted forms can evade it; remote branch
protection is the real backstop.

## Task Marking Convention

- **`[X]`** — done: ONLY when tested/verified AND passing, or explicitly confirmed by user
- **`[~]`** — coded, pending testing: implementation written but not yet verified
- **`[ ]`** — not started
- Never mark `[X]` based on writing code alone. Assume it doesn't work until proven.

## Related

Extends [claude_code_RLM](https://github.com/brainqub3/claude_code_RLM) for code repos + claude-mem. Based on [RLM paper](https://arxiv.org/abs/2512.24601) (MIT CSAIL).
