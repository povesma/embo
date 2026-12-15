# Package embo as a Claude Code Plugin - Task List

PRD and tech-design in this folder. embo ships as the plugin in
`plugin/`, listed by the repo-root `.claude-plugin/marketplace.json`.

## Facts to keep

- `plugin.json` has `name: "embo"`, which gives the `/embo:` prefix. It
  has no `dependencies` key (not valid); claude-mem is checked at run
  time.
- `embo-capture.sh` must NOT be registered in `hooks.json`: it is called
  by `approve-compound.sh`, and registering it makes it fire twice.
- Commands call RLM through the bare `plugin/bin/rlm_repl` wrapper. An
  inline `${CLAUDE_PLUGIN_ROOT}/...` path triggers an approval prompt and
  does not match `allowed-tools` patterns.
- Shipped scripts must be executable; `git mv` keeps the old mode, and a
  non-executable `embo-capture.sh` fails with exit 126.
- A subfolder of `commands/` gives a nested name
  (`commands/research/examine.md` → `/embo:research:examine`).
- Every shippable change needs a version bump, or `/plugin update` does
  not deliver it.
- RLM state stays project-local in `.claude/rlm_state/`.
- `claude plugin validate --strict ./plugin` must pass.

## Done (2026-06-18 to 06-22)

- [X] Manifests, `hooks.json`, components moved under `plugin/`, all
  references renamed to `/embo:*`; strict validation passes.
- [X] `fix-hooks.sh` removes stale manual-install hook entries with
  consent and a backup, and prints removal commands for stale command and
  agent files (21 tests).
- [X] Hooks and RLM resolve their own paths, with a `~/.claude` fallback
  for the manual install.
- [X] Live install from a local path: 14 commands appear, one capture
  marker per command, RLM works on a real project.
- [X] Two-mode `install.sh` (dependencies, or `--standalone`) and
  `uninstall.sh`; plugin status line via `/embo:statusline`; docs for both
  install paths.

## Open

- [~] Windows `install.ps1` / `uninstall.ps1` written, not run; no
  `-StatuslineOnly` mode yet. → task 034
- [ ] Bundle the 5 test subagents. → task 033
- [ ] Rewrite the README Docker testing section for the plugin install.
- [ ] `/embo:health` check 3 probes a `/tmp` file the claude-mem hook
  does not index, so it can report a false failure; probe a project file.
- [ ] Submit embo to the Anthropic community plugin directory.
- [ ] `install.test.sh` case 5b fails (also on `main`). Likely the test's
  stale copy lacks the `embo:auto-refresh` marker the refresh hook has
  required since 0.2.11. Confirm, then fix the fixture or the hook.
  [verify: auto-test]
