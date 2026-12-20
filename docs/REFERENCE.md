# embo Reference

Depth on each feature. For install and first use, see the
[README](../README.md). For common errors, see
[TROUBLESHOOTING.md](../TROUBLESHOOTING.md).

## Prerequisites

### Required

1. **Claude Code** — Anthropic's official CLI (https://claude.ai/download).
2. **Python 3.8–3.12** — for the RLM REPL.
   - macOS: `brew install python@3.12` · Windows: `winget install Python.Python.3.12`
   - Python 3.13+ is not compatible with ChromaDB (used by claude-mem).
3. **claude-mem plugin** — semantic memory (MANDATORY):
   `/plugin marketplace add thedotmack/claude-mem` then
   `/plugin install claude-mem`.
4. **Git repository** — your code must be in a git repo.

### Nice to have

- **Context7 MCP** — library docs lookups (no auth):
  `claude mcp add --transport http --scope user context7 https://mcp.context7.com/mcp`
- **Frontend Design plugin** — UI/UX work:
  `/plugin marketplace add anthropics/claude-code` then
  `/plugin install frontend-design@claude-code-plugins`
- **Playwright MCP** — for the E2E test agents (see [Test subagents](#test-subagents)).

## Manual (no-plugin) install

The recommended install is the plugin (see [README](../README.md#install)).
These steps place the same components under `~/.claude/` by hand — use
only if you cannot use the plugin system. Everything the plugin ships
lives under `plugin/`.

### macOS / Linux

```bash
git clone https://github.com/povesma/embo ~/embo
cd ~/embo

# 1. RLM script + the bin/ programs the commands and hooks call
mkdir -p ~/.claude/rlm_scripts ~/.claude/bin
cp plugin/rlm_scripts/rlm_repl.py ~/.claude/rlm_scripts/
cp plugin/bin/* ~/.claude/bin/
chmod +x ~/.claude/rlm_scripts/rlm_repl.py ~/.claude/bin/*

# 2. Put ~/.claude/bin on PATH (add to ~/.zshrc or ~/.bashrc):
#    export PATH="$HOME/.claude/bin:$PATH"

# 3. Agents
mkdir -p ~/.claude/agents
cp plugin/agents/*.md ~/.claude/agents/

# 4. Commands — into an `embo/` namespace dir so they invoke as /embo:*
#    (the research/ subdir gives /embo:research:examine etc.)
mkdir -p ~/.claude/commands/embo
cp -r plugin/commands/* ~/.claude/commands/embo/

# 5. Hooks (register them — see "Hook setup" below)
mkdir -p ~/.claude/hooks
cp plugin/hooks/*.sh ~/.claude/hooks/
chmod +x ~/.claude/hooks/*.sh

# 6. Status line (optional; requires jq: brew install jq)
cp plugin/statusline.sh ~/.claude/statusline.sh
chmod +x ~/.claude/statusline.sh

# 7. Verify
python3 --version          # 3.8+
~/.claude/bin/rlm_repl --help    # usage: rlm_repl [-h] ...
```

> Upgrading from a pre-plugin manual install (`~/.claude/commands/dev/`,
> giving `/dev:*`)? See the README's
> [Migrating from a manual install](../README.md#migrating-from-a-manual-install).

### Windows

Required: Python 3.8–3.12, Git (includes bash), Node.js 20+, Claude
Code. Recommended: jq (hooks), bun + uv (claude-mem). Optional: gh.

> **Hooks and statusline require bash.** Git for Windows provides it.
> Without bash, a `.sh` hook registered in `settings.json` silently
> drops prompts (the command list shows but typed text disappears).

> **PowerShell 7+ required for the scripts below.** `install.ps1` /
> `uninstall.ps1` use `ConvertFrom-Json -AsHashtable`, which Windows
> PowerShell 5.1 does not have. Run them with `pwsh`
> (`winget install Microsoft.PowerShell`), not the built-in
> `powershell` 5.1.

The Windows scripts mirror the macOS/Linux ones: default mode installs
dependencies, `-Standalone` additionally copies embo into `~/.claude/`.

```powershell
git clone https://github.com/povesma/embo $env:USERPROFILE\embo
cd $env:USERPROFILE\embo

# Dependencies only (use this with the plugin install):
pwsh -ExecutionPolicy Bypass -File .\install.ps1

# Or a standalone (no-plugin) manual install:
pwsh -ExecutionPolicy Bypass -File .\install.ps1 -Standalone

# Remove a standalone install (covers the pre-plugin /dev:* layout too):
pwsh -ExecutionPolicy Bypass -File .\uninstall.ps1
```

`install.ps1` checks Python/Node (reporting the `winget` command if
missing), installs jq via `winget` and bun/uv via their official
installers, all on consent. `-Standalone` copies the plugin tree into
`~/.claude/` under the `/embo:*` namespace and registers the three real
hooks — but skips hook registration if bash is absent (a `.sh` hook with
no bash silently drops prompts).

<details>
<summary>Manual PowerShell steps (if you prefer not to run the script)</summary>

```powershell
winget install Python.Python.3.12   # 3.13+ breaks ChromaDB
winget install Git.Git              # includes bash
winget install jqlang.jq
winget install OpenJS.NodeJS.LTS

git clone https://github.com/povesma/embo $env:USERPROFILE\embo
cd $env:USERPROFILE\embo

New-Item -ItemType Directory -Force -Path "$env:USERPROFILE\.claude\rlm_scripts","$env:USERPROFILE\.claude\bin","$env:USERPROFILE\.claude\agents","$env:USERPROFILE\.claude\commands\embo","$env:USERPROFILE\.claude\profiles"
Copy-Item plugin\rlm_scripts\rlm_repl.py "$env:USERPROFILE\.claude\rlm_scripts\"
Copy-Item plugin\bin\* "$env:USERPROFILE\.claude\bin\"
Copy-Item plugin\agents\*.md "$env:USERPROFILE\.claude\agents\"
Copy-Item plugin\commands\* "$env:USERPROFILE\.claude\commands\embo\" -Recurse
Copy-Item plugin\profiles\*.yaml "$env:USERPROFILE\.claude\profiles\"
if (Get-Command bash -ErrorAction SilentlyContinue) {
  New-Item -ItemType Directory -Force -Path "$env:USERPROFILE\.claude\hooks"
  Copy-Item plugin\hooks\*.sh "$env:USERPROFILE\.claude\hooks\"
}
python --version
```
</details>

Windows notes: use `python` / `py -3` instead of `python3`; backslash
paths; add `~/.claude/bin` to PATH.

## Hooks

embo ships these hooks. **Plugin install registers them automatically**
(via `hooks/hooks.json`). A **manual install** must register them by
hand (see below). All require `jq`; all fail open on error (any internal
failure exits 0, never wedges Claude). The table says which hooks
deliberately refuse something.

| Hook | Event | Purpose | Disable |
|------|-------|---------|---------|
| `context-guard.sh` | `UserPromptSubmit` | Warns when context window is ≥ threshold before new dev work | `CONTEXT_GUARD_THRESHOLD=101` in `settings.json` env |
| `behavioral-reminder.sh` | `UserPromptSubmit` | Injects rule-tag reminders; targeted on criticism, implementation, git requests | `BEHAVIORAL_REMINDER_DISABLED=1` in `settings.json` env |
| `approve-compound.sh` | `PreToolUse` (Bash) | Auto-approves a Bash command when every subcommand (after stripping redirects/env/wrappers, splitting on `&& \|\| ; \| &`) already matches your `permissions.allow` and none matches `deny`. Also approves embo's own read-only start-up commands, `embo-privacy report` and `embo-next rank`, without an allow rule; add a `deny` rule to block them. Falls through to the normal prompt on anything unparseable; never overrides `deny` or protected-dir checks | Remove the `PreToolUse` matcher |
| `main-branch-guard.sh` | `PreToolUse` (`Edit\|Write\|NotebookEdit\|Bash`) | Refuses edits and history mutations while a protected branch (`main`/`master`) is checked out, and refuses pushes targeting a protected ref from anywhere; also nudges when the branch does not match the active task. Modes come from the profile (`protected_branch_mode`, `branch_task_mode`: `block`/`warn`/`off`). **Best-effort**: Bash is Turing-complete, so wrapped or scripted forms can evade it — pair it with remote branch protection, the real backstop | Set the modes to `off` in your profile, or remove the `PreToolUse` matcher |
| `embo-capture.sh` | (helper, not a registered hook) | Output capture wrapper for filtered pipelines only (`\| grep`, `\| head` and similar): the unfiltered output is saved to `tmp/cap/` and shown as a `[embo-capture]` marker with the path and the real exit code (see below). Other commands run as written; Claude Code saves their long output itself | Remove the `approve-compound.sh` registration |
| `embo-telemetry-start.sh` | `SessionStart` | Records the session start time (epoch) for duration tracking | Remove the `SessionStart` entry |
| `embo-telemetry-write.sh` | `Stop` | Writes one per-session telemetry record (tool counts, per-tool breakdown, failed calls, embo commands, profile, duration) to `.claude/embo_state/telemetry/`; sweeps records older than 90 days | Remove the `Stop` telemetry entry |
| `embo-telemetry-subagent.sh` | `SubagentStop` | Folds a subagent's own tool calls into the session breakdown (a flat parent scan misses them) | Remove the `SubagentStop` entry |
| `session-identity.sh` | `SessionStart` | Creates the session's state file as "not started"; keeps the stage when a session is resumed or compacted | Remove the `SessionStart` entry |
| `session-prompt-state.sh` | `UserPromptSubmit` | Names a session after its project on its first `/embo:start`, e.g. `my-app-3f` (in a git worktree `my-app-feat-cart-3f`), unless it already has a name; sets the stage back to "started" when you continue after `/embo:wrapup`; records a headless start | Remove the `UserPromptSubmit` entry |
| `closing-check.sh` | `Stop` | Sends a turn back once when it offers you a choice in prose instead of a dialog, or shows the `/embo:start` summary without a menu. After `/embo:wrapup` it requires the wrap-up banner and no offer. Never refuses in a headless session. Logs each ending, without its text, to `.claude/embo_state/closing-check.log` | `EMBO_CLOSING_CHECK=off` in `settings.json` env (still logs) |
| `wrapup-guard.sh` | `PreToolUse` (`AskUserQuestion`) | Refuses a menu in the turn that ends `/embo:wrapup`, until your next prompt | `EMBO_CLOSING_CHECK=off` in `settings.json` env |

### Hook setup

**Plugin install:** registration is automatic. For fully prompt-free
operation, add to `permissions.allow` in `~/.claude/settings.json`
(plugins cannot set permissions for you):

```json
"Bash(rlm_repl *)",
"Bash(embo-task-state *)",
"Bash(embo-next *)",
"Bash(bash */hooks/embo-capture.sh *)",
"Bash(bash */hooks/fix-hooks.sh *)"
```

Without these you get a one-time "allow?" per command — choose **Always
allow**. (RLM runs as a bare `rlm_repl`, never inline `${...}`, so a
simple rule matches — Claude Code prompts unconditionally for any
command containing shell expansion.)

**Manual install:** also register the hooks:

```json
"hooks": {
  "PreToolUse": [
    { "matcher": "Bash",
      "hooks": [ { "type": "command",
                   "command": "bash ~/.claude/hooks/approve-compound.sh" } ] },
    { "matcher": "Edit|Write|NotebookEdit|Bash",
      "hooks": [ { "type": "command",
                   "command": "bash ~/.claude/hooks/main-branch-guard.sh" } ] },
    { "matcher": "AskUserQuestion",
      "hooks": [ { "type": "command",
                   "command": "bash ~/.claude/hooks/wrapup-guard.sh" } ] }
  ],
  "UserPromptSubmit": [
    { "hooks": [
        { "type": "command", "command": "bash ~/.claude/hooks/context-guard.sh" },
        { "type": "command", "command": "bash ~/.claude/hooks/behavioral-reminder.sh" },
        { "type": "command", "command": "bash ~/.claude/hooks/session-prompt-state.sh" }
    ] }
  ],
  "SessionStart": [
    { "hooks": [
        { "type": "command", "command": "bash ~/.claude/hooks/session-identity.sh" }
    ] }
  ],
  "Stop": [
    { "hooks": [
        { "type": "command", "command": "bash ~/.claude/hooks/closing-check.sh" }
    ] }
  ]
}
```

and add `"Bash(~/.claude/hooks/embo-capture.sh *)"` to `permissions.allow`.
The four session hooks (`session-identity.sh`, `session-prompt-state.sh`,
`closing-check.sh`, `wrapup-guard.sh`) read the session stage through
`~/.claude/bin/embo-session-state`, copied in step 1.

**Your allowlist stays yours.** The hook only auto-approves commands
whose every segment already matches *your* rules. `$(...)`, backticks,
heredocs, backgrounded (`&`) and interactive commands (`ssh`, `vim`,
`sudo`, …) are never auto-wrapped; unparseable commands fall back to the
normal prompt.

### Shape guard (part of `approve-compound.sh`)

Independently of the allow/deny matching above, the same hook refuses
("embo shape guard: …") a handful of command *shapes* outright: command
substitution, a nested shell, a loop, an environment-variable prefix,
and `/dev/null` as an argument.

A path outside the project (an absolute path, a `~` path, a `../`
climb) is **not** refused. Claude Code's own permission flow decides
such a command: it runs when your allow rules cover it, otherwise you
answer the normal permission dialog in the session.

Disable the whole shape guard (not recommended — this also drops the
command-substitution/loop/env-prefix checks) with
`EMBO_SHAPE_GUARD_DISABLED=1` in `settings.json` env.

### Filtered pipelines

A pipeline whose trailing segments are pure filters (`head`, `tail`,
`grep`, `sed`, `awk`, `cut`, `wc`, `sort`, `uniq`, `jq`, `tr`, `column`)
is decomposed: the upstream runs alone with its full unfiltered stdout
saved (stderr separate), then the filter chain runs over the saved copy:

```
[embo-capture] filtered view — full output:
  <path>  (<N> lines, <M> bytes, upstream exit=<EU>, filter exit=<EF>)
```

The wrapper exits with the filter's code (native pipe semantics); the
upstream's true code is in the marker. If the filter missed something,
the full output is already on disk — no re-run. Decomposition is skipped
(runs as a normal whole-compound wrap, or falls through) for: follow
forms (`tail -f`, `watch`, `journalctl -f`, `yes`), early-exit
(`grep -q`), in-place (`sed -i`), `xargs`, quoted pipes, and anything
ambiguous.

Tuning (env in `settings.json`): `EMBO_CAPTURE_MAX_LINES` /
`EMBO_CAPTURE_MAX_BYTES` (inline thresholds, default 10/300),
`EMBO_CAPTURE_PREVIEW_LINES` (default 5), `EMBO_CAPTURE_DIR`
(default `tmp/cap`).

### Session telemetry (`embo-usage`)

The three `embo-telemetry-*` hooks record one JSONL line per session
under `.claude/embo_state/telemetry/` (gitignored, never committed).
Each record holds the active profile, session duration, total tool
calls, a per-tool breakdown (subagent calls included), the number of
failed calls, and the embo commands used. Records are per-session
files, so parallel worktree sessions never collide; files older than
90 days are swept automatically.

`embo-usage` reads them:

```
embo-usage                 # table of every recorded session
embo-usage --last 10       # the 10 most recent
embo-usage --profile fast  # only sessions run under the fast profile
embo-usage --stats         # totals, mean/median tool calls, profile mix
embo-usage --json          # the same stats as a JSON object
```

Use it to check whether a profile change actually reduced tool calls,
or to find which sessions were the most expensive. For fully
prompt-free access, add `"Bash(embo-usage *)"` to `permissions.allow`.
No API token counts are recorded — hooks cannot see them; the metric
is tool calls, not tokens.

### Docs-first enforcement (prompt-based, not a hook)

Enforced through command-file instructions, not a hook. Claude assesses
context before editing: documented task → proceed; research/POC → allow
with note; undocumented → warn and suggest documenting first. A
PreToolUse hook approach was attempted and abandoned (it broke Shift+Tab
"Allow all edits" and could not reason about semantic context) — see
`tasks/010-DOCS-FIRST-GUARD/`.

## Statusline

`statusline.sh` shows live session info across **two rows** — the long
items (path, branch) get row 1 so they never push the metrics off-screen:

```
~/AI/my-project | feature/my-branch
embo:▶ | Sonnet 4.6 | 30K/200K $0.072 | ctx 6% | mem:2m | 09:32:39
```

### Output format contract (for external consumers)

The output is colored human-readable text (ANSI escape codes), not a data
feed. A program consuming it should strip ANSI codes, then split each row
on the literal ` | ` separator. The layout is stable:

- **Row 1 — identity:** `<path> | <branch>`
  - `<path>`: working directory, home-abbreviated (`~/…`).
  - `<branch>`: current git branch. **Omitted entirely (no empty field)
    when not in a git repo** — row 1 is then just the path.
- **Row 2 — metrics:** `embo:<stage> | <model> | <used>/<total> $<cost> | ctx <pct>% | mem:<freshness> | <HH:MM:SS>`
  - `embo:<stage>` leads the row so `<model>` is flanked by a pipe on
    **both** sides (`| model |`) — a consumer matching model with a
    both-sides-pipe regex keeps working.
  - `embo:<stage>`: session stage — `○` not started, `▶` started,
    `wrapup <step>/<total> <label>` while `/embo:wrapup` runs, `✓`
    wrapped up, `?` when the stage cannot be read.
  - `<model>`: model display name, pipe-flanked.
  - `<used>/<total>`: context tokens used / window size, short form
    (`30K`, `200K`); `?` when unknown.
  - `mem:<freshness>`: see below.

Stability contract: row order, the ` | ` separator, and each segment's
position are stable. New segments are appended within their row, never
inserted mid-row, so a positional parser keeps working.

### Session data file

A program that needs the numbers rather than the text can read a file.
On every redraw the status line saves the JSON it received from Claude
Code, unchanged, to
`~/.local/state/embo/session-state/<session_id>.cc.json` (under
`$XDG_STATE_HOME` when set), readable only by you. It holds what Claude
Code sends to a status line, such as the working directory, model, cost
and context use. The path and name are stable.

- **Turn it off:** create an empty file
  `~/.config/embo/statusline-data-off` (under `$XDG_CONFIG_HOME` when
  set). Files already saved stay until deleted.
- **Clean-up:** `/embo:start` deletes session files older than 14 days
  (`EMBO_SESSION_STATE_PRUNE_DAYS`) once the folder holds 50 or more.

The `mem:` segment = minutes since the most recent claude-mem
observation, traffic-light colored: green ≤10 min, yellow 11–30,
red >30; `mem:idle` (worker up, DB empty), `mem:DOWN` (unreachable),
`mem:NOCURL` (no `curl`). Freshness check is loopback-only
(`127.0.0.1:37777`, 2 s timeout) so a hung worker can't stall it.

A Claude Code plugin cannot register the main statusline (it is read
only from the user's `settings.json`, and `${CLAUDE_PLUGIN_ROOT}` does
not resolve in a `statusLine` command), so enabling it is a one-time
user step. Three equivalent ways, all running the same bundled helper:

- **Plugin users** — run `/embo:statusline` inside Claude Code, or from
  a terminal without it:
  ```bash
  bash ~/.claude/plugins/cache/embo/embo/*/bin/statusline-setup
  ```
- **Standalone / clone users** — `bash install.sh --statusline-only`.

The helper copies `statusline.sh` to the stable `~/.claude/statusline.sh`
and sets `statusLine` to point there. It repairs a stale embo entry
(including a blank `${CLAUDE_PLUGIN_ROOT}` one) but leaves a custom
statusline untouched. The `statusline-refresh` SessionStart hook keeps
the copy current after later plugin updates. Restart Claude Code to see
it. (Manual fallback: copy the script yourself and add
`{ "statusLine": { "type": "command", "command": "~/.claude/statusline.sh" } }`
to `settings.json`.)

Restart Claude Code after editing `settings.json`.

## Profiles

A profile controls code style, testing approach, workflow strictness,
RLM/memory enablement, and MCP requirements.

| Profile | Description |
|---------|-------------|
| `quality` | Full workflow — docs-first, TDD, RLM + claude-mem, Context7 required |
| `fast` | Speed mode — test-after, relaxed docs, no corrections |
| `minimal` | Bare bones — no RLM, no memory, no ceremony |
| `research` | Evidence-driven research profile |

```text
/embo:profile list           # available profiles
/embo:profile use quality    # activate
/embo:profile off            # defaults
```

Profiles live in `~/.claude/profiles/` (user) and `.claude/profiles/`
(project); project overrides user by name. Create a custom one by
copying a built-in (`plugin/profiles/quality.yaml` is the schema).

**Current limitation:** profiles are prompt-based — they instruct
`/embo:*` commands to skip/include steps but do not toggle hooks or MCP
connections. So claude-mem hooks still capture under `minimal`, MCP
servers stay connected, and the statusline keeps running.

## Test subagents

Five specialized test agents run in isolated contexts (to prevent
implementation bias), invoked via the `Task` tool from `/embo:impl`.
(They are documented here but ship separately — see task 033.)

| Agent | Model | Purpose | Requires |
|-------|-------|---------|----------|
| `test-backend` | Haiku | Write & run unit/integration tests; auto-detects pytest, vitest, jest, go test, cargo test, phpunit | Test framework in project |
| `test-review` | Sonnet | Adversarial gap analysis — finds what tests missed; writes nothing | — |
| `test-e2e-planner` | Sonnet | Explore live app, produce a markdown test plan | Playwright MCP |
| `test-e2e-generator` | Sonnet | Convert plan into `.spec.ts`, verifying selectors live | Playwright MCP |
| `test-e2e-healer` | Sonnet | Debug & repair failing Playwright tests | Playwright MCP |

Order: after backend changes, `test-backend` → `test-review`; after
frontend, `test-e2e-planner` → `test-e2e-generator` → `test-e2e-healer`;
run `test-review` last — it finds gaps the others missed.

**Playwright MCP** (for E2E agents) — add to `~/.claude/mcp.json`:

```json
{ "mcpServers": { "playwright-test": {
  "command": "npx", "args": ["@playwright/mcp@latest"] } } }
```

**Updating the Playwright forks.** The three E2E agents are forks of
Playwright's official agents; each carries an `UPSTREAM SOURCE` header
with source URL + fetch date. To update: download the upstream agent,
diff against your copy, re-apply changes preserving lines between
`<!-- # CUSTOM -->` / `<!-- # END CUSTOM -->`, bump the `fetched:` date,
and copy back.

## RLM usage

### Excluding vendor paths

`init-repo` indexes every tracked file by default, which bloats the
index on repos with large vendor trees (e.g. a PHP `html/` with 17,000
third-party files). Keep it small with a committed `.rlmignore`:

```gitignore
# .rlmignore — gitignore-lite syntax
html/**
vendor/**
!vendor/CHANGELOG.md   # rescue specific files with leading !
```

`rlm_repl init-repo` auto-discovers `.rlmignore` from cwd up to the repo
root and prints a per-pattern breakdown. One-off alternative:

```bash
rlm_repl init-repo . --exclude 'html/**' --exclude 'vendor/**'
```

Other flags: `--include 'scripts/**'` (allowlist mode — only matching
files kept), `--exclude-from FILE`, `--no-rlmignore`.

### Chunk size & languages

```bash
rlm_repl exec -c "chunk_indices(size=150000)"   # ~200,000 chars default
```

To add languages, edit `LANGUAGE_MAP` in `rlm_repl.py`. To change which
files are indexed, adjust `.gitignore` or `_discover_git_files()`.

## Performance & cost

- **Init**: 30–60s (one-time per repo) · **Start**: 20–30s/session ·
  **Planning**: 30–60s/command · **Implementation**: +20s/task overhead.
- Trade-off: slower but higher quality.
- Models: Opus (orchestration), Haiku (chunk analysis). ~2–3× the cost
  of pure claude-mem, but saves hours of debugging/refactoring.

## Docker development & testing

> **Not re-verified post-plugin.** The flow below was updated for the
> plugin layout but not re-run end-to-end in a container;
> `docker-compose.yml` may still reference the old `cp` setup. Treat as
> a starting point.

With the repo mounted at `/workspace`, load the plugin from its dir:

```bash
docker compose build
docker compose run --rm dev-test claude --plugin-dir /workspace/plugin
```

Non-interactive (no MCP tools — claude-mem unavailable, memory steps
degrade):

```bash
docker compose run --rm dev-test bash -c \
 'claude --plugin-dir /workspace/plugin -p "$(cat /workspace/plugin/commands/health.md)"'
```

Interactive via tmux (full plugin support; install both plugins):

```bash
docker compose run -d --name embo-test dev-test bash -c 'sleep infinity'
docker exec embo-test tmux new-session -d -s claude 'claude'
docker exec embo-test tmux send-keys -t claude '/plugin marketplace add /workspace' Enter
docker exec embo-test tmux send-keys -t claude '/plugin install embo@embo' Enter
docker exec embo-test tmux send-keys -t claude '/embo:health' Enter
docker exec embo-test tmux capture-pane -t claude -p -S -50
docker rm -f embo-test
```

Limitations: `-p` mode times out on MCP tools
([known issue](https://github.com/anthropics/claude-code/issues/34131));
Chroma vector search is disabled in containers (SQLite search works) due
to the chroma-mcp spawn storm
([#1063](https://github.com/thedotmack/claude-mem/issues/1063)) — neither
affects native installs.

## Related projects

- **[claude_code_RLM](https://github.com/brainqub3/claude_code_RLM)** —
  original RLM for text files (embo's foundation); embo extends it to
  code repos (multi-language indexing, git integration, full workflow)
  and adds claude-mem for cross-session memory.
- **[RLM Paper](https://arxiv.org/abs/2512.24601)** — Recursive Language
  Models (Zhang, Kraska, Khattab, MIT CSAIL).
