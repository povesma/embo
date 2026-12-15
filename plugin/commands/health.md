---
description: >
  Verify embo's dependencies are present and working: RLM REPL,
  claude-mem MCP tools, and the capture/approve hooks.
---

# Verify embo System Dependencies

Check that RLM state, claude-mem plugin, and PostToolUse hook are all
operational. Renders a combined summary table with fix instructions.

## When to Use

- After fresh install to confirm everything is wired correctly
- When commands behave unexpectedly, to diagnose the failure layer
- After system changes (OS upgrade, plugin updates, new shell profile)

## Process

**Get the profile via `embo-profile show`** (or reuse it from session
context if already loaded). Use its values to determine which checks to
run and which MCPs to validate. (claude-mem is always on.)

**Delegation checkpoint (per RULE:DELEGATE trigger 5).** Fixed checks
run inline; if a failure becomes an open-ended troubleshooting loop,
offer to run it in a subagent (marker `[delegate:trigger-5]`).

**Run all checks even if earlier ones fail. Collect results first,
then render the combined summary at the end.**

### Check 1 — RLM State

**(Skip if profile `tools.rlm` is `false` — mark as "skipped")**

```bash
rlm_repl status
```

| Outcome | `rlm_result` |
|---------|-------------|
| `Total files:` > 0 | pass · notes: `"{N} files indexed"` |
| `No such file or directory` | fail · notes: `"rlm_repl.py not found"` · fix: `"Run: bash install.sh from the repo root"` |
| Error / missing state.pkl | fail · notes: `"state.pkl not found or index error"` · fix: `"Run: /embo:init"` |
| `Total files: 0` | fail · notes: `"Index is empty"` · fix: `"Run: /embo:init"` |

### Check 2 — `yq` (profile system dependency)

`embo-profile` hard-requires `yq` for YAML parsing.

```bash
yq --version
```

- **Pass**: notes the version.
- **Fail** (`command not found`): notes `"yq not installed"` · fix:
  `"Install yq: brew install yq (macOS) or your package manager's yq"`.

### Check 3 — claude-mem Plugin

claude-mem is a mandatory core system; this check always runs.

```
mcp__plugin_claude-mem_mcp-search__search(query="health check probe", limit=1)
```

- **Pass** (tool returns, even 0 results): notes `"Responding"`
- **Fail** (tool errors): notes `"MCP tool error"` · fix: `"Run /plugin list — look for claude-mem. If missing: /plugin marketplace add thedotmack/claude-mem"`

### Check 4 — PostToolUse Hook End-to-End

```bash
date +%s   # → token = "hc-{timestamp}"
```

Write `/tmp/claude-mem-{token}.md`:
```
# Health Check Probe
[TYPE: HEALTH-CHECK]
[TOKEN: {token}]
```

Read `/tmp/claude-mem-{token}.md` (triggers hook), then:

```bash
sleep 2
```

```
mcp__plugin_claude-mem_mcp-search__search(query="{token}", limit=1)
```

- **Pass** (≥ 1 result): notes `"Observation captured"`
- **Fail** (0 results): notes `"Observation not found (may be timing or hook misconfigured)"` · fix: `"Verify PostToolUse hook in ~/.claude/settings.json — see README.md §Hook Setup"`

### Check 5 — Profile MCP Requirements

**(Skip if no active profile or profile has empty `mcps` lists)**

Read `mcps.required` and `mcps.optional` from the active profile.
For each required MCP, attempt a basic tool call to verify it's
responsive:
- `context7`: call `mcp__context7__resolve-library-id` with a
  known library
- `playwright`: call `mcp__playwright__browser_snapshot` or similar
- Other MCPs: attempt any available tool from that server

| MCP | Required? | Status | Notes |
|-----|-----------|--------|-------|
| {name} | required/optional | ✅/❌/⚠️ | {result} |

- Required MCPs that fail → ❌ with fix suggestion
- Optional MCPs that fail → ⚠️ warning only

### Check 6 — Session-state file

The SessionStart hook writes a per-session state file (phase `new`);
`/embo:start` advances it to `started`. This check asks the writer about
the file for the live session and flags its absence — a live session
with no state file means the SessionStart writer never fired.

```bash
embo-session-state check ${CLAUDE_SESSION_ID}
```

The literal `${CLAUDE_SESSION_ID}` token is substituted by Claude Code
before the Bash call. Do not read the state file by path (`cat`, Read):
it lives outside the working directory, so that triggers a permission
prompt.

| Output | `state_result` |
|---------|---------------|
| `ok <phase>` | pass · notes: `"phase: {phase}"` |
| `missing` | fail · notes: `"No session-state file for this session"` · fix: `"Check the SessionStart hook (hooks/session-identity.sh) is registered in hooks.json"` |
| `corrupt` | fail · notes: `"session-state file is corrupt"` · fix: `"It is rebuilt on the next /embo:start"` |
| non-zero exit | fail · notes: the error line · fix: `"Run /reload-plugins; the installed embo may predate the check subcommand"` |

### Render Summary

```
## embo Health Check

| Component         | Status | Notes                 |
|-------------------|--------|-----------------------|
| RLM state         | ✅/❌  | {rlm_result.notes}   |
| claude-mem plugin | ✅/❌  | {mem_result.notes}   |
| PostToolUse hook  | ✅/❌  | {hook_result.notes}  |
| Session-state     | ✅/❌  | {state_result.notes} |
```

- **0 failures**: print `All systems operational. Ready for /embo:start`
- **≥ 1 failure**: print `{N} issue(s) found:` then for each failed check:
  ```
  ❌ {name} — {notes}
     → {fix}
  ```
