#!/usr/bin/env bash
# Plain-Bash assertions that the command bodies carry their
# session-state wiring (no framework).
# Run: bash plugin/commands/wiring.test.sh
# Exits non-zero if any assertion fails.
#
# These are static checks on the shipped command Markdown — they do not
# run the commands. Live behaviour is covered by the manual-run-claude
# subtasks in the task list.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN="$(cd "$HERE/.." && pwd)"

PASS=0
FAIL=0

assert_contains() {
  local desc="$1" file="$2" needle="$3"
  if grep -qF "$needle" "$file" 2>/dev/null; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL: %s\n  file:   %s\n  needle: [%s]\n' "$desc" "$file" "$needle"
  fi
}

assert_absent() {
  local desc="$1" file="$2" needle="$3"
  if grep -qF "$needle" "$file" 2>/dev/null; then
    FAIL=$((FAIL + 1))
    printf 'FAIL: %s\n  file:   %s\n  found:  [%s]\n' "$desc" "$file" "$needle"
  else
    PASS=$((PASS + 1))
  fi
}

# ---- 3.1 start.md / wrapup.md wrapper calls ----

test_start_calls_start() {
  assert_contains "start.md calls embo-session-state start with the session id" \
    "$PLUGIN/commands/start.md" 'embo-session-state start ${CLAUDE_SESSION_ID}'
}

test_wrapup_calls_wrapup() {
  assert_contains "wrapup.md calls embo-session-state wrapup with the session id" \
    "$PLUGIN/commands/wrapup.md" 'embo-session-state wrapup ${CLAUDE_SESSION_ID}'
}

test_wrapup_reports_progress() {
  local n label
  n=1
  for label in tasks untracked compact git report; do
    assert_contains "wrapup.md reports progress step $n ($label)" \
      "$PLUGIN/commands/wrapup.md" \
      "embo-session-state progress \${CLAUDE_SESSION_ID} $n 5 $label"
    n=$((n + 1))
  done
}

test_wrapup_ends_with_banner() {
  assert_contains "wrapup.md prints the SESSION WRAPPED UP banner" \
    "$PLUGIN/commands/wrapup.md" 'SESSION WRAPPED UP'
  assert_contains "wrapup.md banner tells the user to /clear then /embo:start" \
    "$PLUGIN/commands/wrapup.md" 'To continue: run /clear (or open a new session), then /embo:start.'
  assert_absent "wrapup.md no longer plans for work resuming in the same session" \
    "$PLUGIN/commands/wrapup.md" 'If work resumes'
  assert_contains "start.md RESPONSE-STYLE exempts the wrap-up turn" \
    "$PLUGIN/commands/start.md" 'The one exception is the `/embo:wrapup` turn'
}

test_start_examples_have_four_args() {
  # An example that drops the session id taught a live call to drop it.
  local line count bad seen first
  bad=0
  seen=0
  while IFS= read -r line; do
    seen=$((seen + 1))
    count="$(printf '%s\n' "$line" | wc -w | tr -d ' ')"
    if [ "$count" != "6" ]; then
      bad=$((bad + 1))
      printf 'FAIL: start example without 4 arguments: [%s]\n' "$line"
    fi
    first="$(printf '%s\n' "$line" | awk '{print $3}')"
    if [ "$first" != '${CLAUDE_SESSION_ID}' ]; then
      bad=$((bad + 1))
      printf 'FAIL: start example whose first argument is not the session id: [%s]\n' "$line"
    fi
  done < <(grep -oE 'embo-session-state start [^`]*' "$PLUGIN/commands/start.md" \
             | sed -E 's/[[:space:]]+$//')
  if [ "$seen" -eq 0 ]; then
    bad=$((bad + 1))
    printf 'FAIL: no embo-session-state start example found in start.md\n'
  fi
  if [ "$bad" -eq 0 ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); fi
}

test_wrapup_skip_keeps_progress_call() {
  assert_absent "wrapup.md Step 1 does not skip Step 3 as a whole" \
    "$PLUGIN/commands/wrapup.md" 'skip Step 3 (compaction).'
  assert_contains "wrapup.md Step 1 keeps Step 3's progress call when skipping" \
    "$PLUGIN/commands/wrapup.md" "still run Step 3's progress call"
}

test_start_says_to_quote_root_with_spaces() {
  assert_contains "start.md says how to quote a root with spaces" \
    "$PLUGIN/commands/start.md" "~/'my code'/embo"
}

test_health_reads_state_file() {
  assert_contains "health.md asks the writer to check the session-state file" \
    "$PLUGIN/commands/health.md" 'embo-session-state check ${CLAUDE_SESSION_ID}'
  assert_absent "health.md does not read the state file by path" \
    "$PLUGIN/commands/health.md" 'cat "$(embo-session-state path'
}

# ---- 5.2 marker string removed from plugin/ (grep check) ----

test_marker_gone_from_plugin() {
  # The marker string must not survive in any shipped command/hook/script.
  # Exclude this test file itself, which names the string to check for it.
  local hits
  hits="$(grep -rlF --exclude='*.test.sh' 'embo-start: complete' "$PLUGIN" 2>/dev/null \
          | wc -l | tr -d ' ')"
  if [ "$hits" = "0" ]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL: the embo-start marker still appears in plugin/ (%s file[s])\n' "$hits"
    grep -rlF --exclude='*.test.sh' 'embo-start: complete' "$PLUGIN" 2>/dev/null
  fi
}

test_first_start_menu_has_no_wrapup() {
  assert_absent "start.md's first-start menu does not list wrap up" \
    "$PLUGIN/commands/start.md" 'review critically / wrap up'
  assert_absent "closing-check's start-menu demand does not list wrap up" \
    "$PLUGIN/hooks/closing-check.sh" 'review critically / wrap up'
  assert_contains "start.md says not to offer wrap up on a first start" \
    "$PLUGIN/commands/start.md" 'Do not offer wrap up here'
}

# ---- next-step ranking wiring ----

test_start_ranks_with_embo_next() {
  assert_contains "start.md Batch A ranks with embo-next" \
    "$PLUGIN/commands/start.md" 'embo-next rank --session ${CLAUDE_SESSION_ID}'
  assert_contains "start.md records the picked task" \
    "$PLUGIN/commands/start.md" 'embo-next choose --session ${CLAUDE_SESSION_ID}'
  assert_contains "start.md allows embo-next without a prompt" \
    "$PLUGIN/commands/start.md" 'Bash(embo-next *)'
}

test_scout_no_longer_ranks() {
  assert_absent "session-scout no longer ranks by modification time" \
    "$PLUGIN/agents/session-scout.md" 'modification recency'
  assert_contains "session-scout details the top-ranked task it is given" \
    "$PLUGIN/agents/session-scout.md" 'top-ranked task'
}

test_impl_ranks_at_task_end() {
  assert_contains "impl.md ranks the next task when a task or story ends" \
    "$PLUGIN/commands/impl.md" 'embo-next rank --session ${CLAUDE_SESSION_ID}'
  assert_contains "impl.md records the picked task" \
    "$PLUGIN/commands/impl.md" 'embo-next choose --session ${CLAUDE_SESSION_ID}'
}

test_wrapup_saves_choices() {
  assert_contains "wrapup.md reads pending choices" \
    "$PLUGIN/commands/wrapup.md" 'embo-next pending'
  assert_contains "wrapup.md clears saved choices" \
    "$PLUGIN/commands/wrapup.md" 'embo-next done'
  assert_contains "wrapup.md compaction keeps the Why next line" \
    "$PLUGIN/commands/wrapup.md" '**Why next**'
}

test_tasks_template_has_priority_fields() {
  assert_contains "tasks.md template has the Priority line" \
    "$PLUGIN/commands/tasks.md" '**Priority**: high | medium | low'
  assert_contains "tasks.md template has the Blocks line" \
    "$PLUGIN/commands/tasks.md" '**Blocks**:'
}

test_start_ranks_with_embo_next
test_scout_no_longer_ranks
test_impl_ranks_at_task_end
test_wrapup_saves_choices
test_tasks_template_has_priority_fields

test_start_reads_only_readme_opening() {
  assert_contains "start.md limits the README read" \
    "$PLUGIN/commands/start.md" 'README.md`, with `limit: 40`'
}

test_start_reads_only_readme_opening
test_start_calls_start
test_wrapup_calls_wrapup
test_wrapup_reports_progress
test_wrapup_ends_with_banner
test_start_examples_have_four_args
test_wrapup_skip_keeps_progress_call
test_start_says_to_quote_root_with_spaces
test_health_reads_state_file
test_marker_gone_from_plugin
test_first_start_menu_has_no_wrapup

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
