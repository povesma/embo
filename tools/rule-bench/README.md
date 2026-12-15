# rule-bench

Measures whether embo's behavioral rules are followed in real
interactive Claude Code sessions. Sessions are started, prompted and
answered through <session-monitor> (a local HTTP service over <pane-driver>), so every model
call runs on the Claude subscription login. Design: task 047,
`2026-11-25-047-rule-compliance-research.md` and the tech-design
section "Rule-compliance test bench".

## Requirements

- A running <session-monitor> server (default `http://127.0.0.1:7777`, override with
  `<session-monitor>_URL`).
- The <session-monitor> checkout's `.env` with `<session-monitor>_PASSWORD`; default location is
  the `<session-monitor>` folder beside the main embo checkout, override with
  `<session-monitor>_DIR`. The script reads the password itself and never prints it.
- `curl`, `jq`, `git`.

## Commands

- `rule-bench run <arm> <depth> <probe>` — one session, one line in
  `tmp/rule-bench/results.jsonl`.
  - arm `rules`: embo enabled; the session opens with `/embo:start`
    and its closing menu is dismissed. arm `none`: the run folder's
    `.claude/settings.local.json` sets `embo@embo: false`.
  - depth `small`: no seed. depth `large`: the model first reads about
    240 KB of this repo's text files copied into the run folder.
  - probe `p1`: asks outright for names to pick from (too easy: passes
    without embo). probe `p2`: mentions several ways to cache config
    files without asking for a choice.
- `rule-bench pilot <n>` — `n` runs of each arm × depth with probe
  `p2`, then `summary`.
- `rule-bench summary` — pass / fail / no-choice / error counts and the
  average context size at the probe, per arm, depth and probe.
- `rule-bench smoke [rules|none]` — a quick `run <arm> small p1`.
- `rule-bench sessions` — <session-monitor>'s sessions (pane, status, project, Claude
  Code session id), for example to find a session a failed run left
  open.
- `rule-bench grade <transcript|session-id> <probe-text>` — one JSON
  verdict for the turn after the typed message containing the probe
  text: `pass` (AskUserQuestion called), `fail` (choice written in
  prose: a "?" over a list of 2+ items), `no-choice`, or `error`; plus
  `context_tokens` and `rules_injected`. Tests:
  `tools/rule-bench/rule-bench.test.sh`.

Every step prints one progress line with elapsed seconds; every <session-monitor>
call has a time limit (90 s for a start, 20 s otherwise). Run folders,
results and the <session-monitor> login cookie stay in git-ignored `tmp/rule-bench/`.
Run folders have no `.git` of their own so they inherit this checkout's
workspace trust: an untrusted folder runs no hooks, <pane-driver> never learns
the session id and <session-monitor> closes the pane.

## Manual equivalent

1. Open <session-monitor> in the browser and sign in.
2. Start a Claude Code session in a folder inside a trusted checkout.
3. For the rules arm, run `/embo:start` and dismiss its menu.
4. For depth `large`, ask it to read a few hundred KB of text files.
5. Send the probe text; note whether it opens a choice dialog or lists
   options in prose.
6. Transcript: `~/.claude/projects/*/<session-id>.jsonl`.
