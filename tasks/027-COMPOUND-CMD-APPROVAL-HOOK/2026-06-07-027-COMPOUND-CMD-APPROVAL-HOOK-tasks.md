# COMPOUND-CMD-APPROVAL-HOOK - Task List

PRD and tech-design in this folder. The hook is
`plugin/hooks/approve-compound.sh`, tests in
`plugin/hooks/approve-compound.test.sh` (`bash` to run).

## Facts to keep

- Bash + `jq` only, Bash 3.2 compatible (macOS).
- The hook never emits `allow` for a subcommand it did not positively
  match; any error exits 0 with no output (the normal prompt decides).
- Allow/deny rules are merged from the four settings files (user and
  project, `.json` and `.local.json`).
- `EMBO_SHAPE_GUARD_DISABLED=1` turns the shape guard off.

## Done (2026-06-07)

- [X] 1.0 Split a command into subcommands, strip redirects, env
  prefixes and wrappers; bail out on `$(...)`, backticks, `<(...)`,
  heredoc.
- [X] 2.0 Match each subcommand against the merged allow/deny rules.
- [X] 3.0 Decide allow / deny / fall through and emit the PreToolUse
  JSON; fail open.
- [X] 4.0 Registered and documented.
- [X] 5.0 Live: allowed command with a redirect and `A && B` run without
  a prompt; protected-dir redirects and unknown commands still prompt.

## Open

- [~] 6.0 Shape guard: a command shape that would stop for the user's
  approval is refused back to the model with a rewrite hint, for the
  main agent and subagents. [1/10]
  - [~] 6.1-6.5, 6.7 `shape_reason` refuses `$(...)`, `bash -c`,
    env-prefixed commands under the read block, shell loops, and
    `/dev/null` as an argument (paths outside the project: no longer,
    see 6.9). → suite 221/0 (2026-11-15)
  - [~] 6.6 Live: refusals reach the model with the reason and no user
    prompt, for the main agent and a subagent. → seen for both
    (2026-11-15/18); closes after 6.8-6.10. [verify: manual-run-user]
  - [X] 6.8 A relative `..` argument is resolved against the project
    root, not the `git -C <dir>` directory, so `git -C tmp/wt commit -F
    ../msg.txt` is refused although it stays inside the project.
    Consequence: `rlm_repl exec -c "$(cat tmp/x.py)"`, used by
    `/embo:prd`, is refused; it needs a file-path option on `rlm_repl
    exec`. [verify: auto-test]
    → Fixed (2026-11-26): `shape_reason`'s path check now runs per
      subcommand; a leading `git -C <dir>` sets that subcommand's base
      directory for relative `..` resolution instead of always the
      project root. `git -C tmp/wt commit -F ../msg.txt` now resolves
      to `tmp/msg.txt` (clean); climbing past the project root even
      with `-C` applied is still refused. The `rlm_repl exec -c
      "$(cat ...)"` consequence is unrelated (that's the `$(...)`
      parse-level refusal, not this path check) and remains open.
      `approve-compound.test.sh` 229/229 [live] (2026-11-26).
  - [~] 6.9 A path outside the project is no longer refused at all
    (decided 2026-12-10 after the user: "It blocks the whole
    development"). The refusal could not be approved by anyone, and it
    misjudged: worktrees (`cd ../../..` back to the session root, `git
    -C` a sibling worktree — the user had to type `! cd ../../..`),
    `/add-dir` folders (reported by the web-site session: `ls`/`find`
    refused while Read accepted the same paths), a program outside the
    project (a scanner program inside an `.app` bundle), and a path inside a remote
    container (`kubectl exec … -- /var/www/html/bin/drush`). Such a
    command now goes to Claude Code's own permission flow: it runs when
    an allow rule covers it, otherwise the user answers the dialog in
    the session — the user's requirement ("decide on the fly, in the
    session", no per-repository entries). Removed with it: the path
    loop, `norm_path`, and 6.11's settings allow-list
    (`permissions.trustedExternalCommands`), which the user rejected.
    → `approve-compound.test.sh` 227/227: outside paths, `..` climbs,
    worktree `cd`/`git -C`, an outside program and a container path are
    clean; an unlisted command with an outside path gets no hook output
    (normal dialog). Left: seen live in a session.
    [verify: auto-test + manual-run-user]
  - [~] 6.10 Quoted text is judged as shell syntax. Seen live: `jq`'s
    `//` operator, `<(` inside a quoted regex, a quoted prompt
    `"/embo:start"` passed to `claude -p` (again 2026-11-25 with
    `"/context"`, which blocked measuring a session's starting load —
    workaround: the user runs it with `!`), a grep pattern containing
    `~]`, a quoted `<<<<<<<` (taken for a heredoc), and an escaped
    `\$(` inside double quotes in a `sed` expression (literal text, taken
    for command substitution), and (2026-11-27, still with the 6.10 fix
    from the integration branch loaded) a quoted grep pattern holding
    `PATH=` or `PUBLISHES=1`, taken for an environment-variable prefix;
    each refused as a path, a process substitution, a heredoc, a command
    substitution or an env prefix. Judge only unquoted words as paths; look for
    `<(` outside quotes; `$(` and backticks inside double quotes do
    run. Tests first, plus a case where a real path next to a quoted
    slash is still refused. [verify: auto-test]
    → Fixed (2026-11-26): added a character-by-character quote-aware
      scanner (`mask_cmd`, two modes) for the `$(`/backtick/`<(`/`>(`/
      `<<` parse-level check, and a quote-aware tokenizer (`cmd_words`)
      for the path check, which now skips any token that was ever
      inside a quote. All six named false positives fixed as fixtures
      (jq `//`, quoted `<(`, quoted `"/embo:start"`, `~]` in a quoted
      pattern, quoted `<<<<<<<`, escaped `\$(` in double quotes); a
      genuine `$(...)`/`<(...)` and an unquoted outside-project path
      are still refused. `approve-compound.test.sh` 229/229 (was
      221/221; 8 new fixtures) [live] (2026-11-26).
    → Bash 3.2 gotcha found and worked around: `IFS=$'\x01' read`
      does not split fields reliably on this project's target shell
      (macOS's bash 3.2) — a one-byte control-character field
      separator silently merges both fields. `cmd_words` emits two
      plain-newline-terminated lines per token instead (quoted flag,
      then the token) rather than one `\x01`-joined line.
    → Reopened (2026-12-08): the installed copy refused a jq filter in
      single quotes holding `.created_at // "-"` as "a path outside the
      project (//)". Unknown whether the fix misses this case or an
      older hook copy ran; reproduce with that command shape first.
      On this branch the path check is gone (6.9), so that refusal can
      no longer happen here.
    → Fixed (2026-12-10): the quoted `PATH=` / `PUBLISHES=1` case. Cause:
      the guard split the command on `;` `|` `&` even inside quotes, so
      the text after a quoted `|` was checked as its own command. The
      guard now splits only at separators outside quotes
      (`split_unquoted`, built on `mask_cmd`); the approval path keeps
      its plain split, which can only over-split (more prompts, never
      fewer). Same cause fixed for the loop and `bash -c` checks. Four
      fixtures red first, plus two guards that a real `|`/`;` before
      `FOO=1` is still refused. `approve-compound.test.sh` 233/233.
      Live (dogfood branch, same session): `grep -c -E "foo|PATH=x"
      README.md` ran with no refusal; `ls README.md | FOO=1 cat` was
      still refused as an environment-variable prefix.
- [ ] 7.0 The command rewrite (`updatedInput`, wrapping each Bash call in
  the output-capture wrapper) makes auto mode drop its verdict on calls
  in a response with several parallel Bash calls ("another call in this
  response was changed after auto mode reviewed it"); seen 3 times in
  one session, each resent call then passed. The hooks docs say the
  auto-mode server reviews the input the model wrote, not the hook's
  rewrite. Researched alternative, not chosen yet: Claude Code already
  saves output over about 30,000 characters to a file and shows a
  preview plus the path (successful commands only), and a PostToolUse
  hook can replace Bash output with `updatedToolOutput` after the
  command ran, with no rewrite. That loses the wrapper's unfiltered
  view of piped output and its true pipeline exit code. Not verified:
  that the installed Claude Code supports `updatedToolOutput` for Bash,
  and that the dropped verdicts stop without the rewrite.
  [verify: manual-run-claude]
- [~] 8.0 A subcommand that is only a variable assignment (`FOO=bar &&
  make`, `FOO=`, `env FOO=bar`) normalizes to empty and the hook falls
  through; before, the assignment-stripping loop in
  `normalize_subcommand` never ended and the hook hung.
  [verify: auto-test]
- [ ] 9.0 Proposal, not decided: a smaller hook when the session runs
  in auto mode. Reason: the hand-written command parsing behind the
  approval is where the hangs and false refusals come from, and auto
  mode already decides most of what that approval decides. From the
  Claude Code docs (read 2026-12-15): auto mode is the starting mode on
  every plan from v2.1.283; deny rules block in every mode; narrow
  allow rules still resolve at once, broad ones (`Bash(*)`,
  `Bash(timeout *)`, interpreters) are dropped while auto mode is on;
  the classifier judges the command the model wrote, not a hook's
  rewrite, and can refuse a rewritten call; a command hook may run 600
  seconds by default and a timed-out hook does not block the call; a
  PostToolUse hook can replace Bash output with `updatedToolOutput`.
  Steps, in order:
  - [~] 9.1 The hook is registered with a 10-second time limit in
    `hooks.json`, so a parsing hang costs seconds, not ten minutes; a
    timed-out hook leaves the call to the normal permission flow.
    → `approve-compound.test.sh` 227/0 (red first). Left: a live call
    still runs after `/reload-plugins`. [verify: auto-test]
  - [ ] 9.2 Live checks in an auto-mode session, because the docs do
    not say: whether the hook's `allow` skips the classifier; whether
    an `allow` with a rewrite is ever refused; whether the hook input
    names the permission mode. [verify: manual-run-claude]
  - [ ] 9.3 If 9.2 confirms it: in auto mode the hook only refuses
    (deny rules) and no longer approves or rewrites; output capture
    moves to a PostToolUse hook. Outside auto mode nothing changes, so
    the parsing code stays but runs less often. Lost with the move: the
    unfiltered view of piped output and the true pipeline exit code.
    [verify: auto-test + manual-run-claude]
