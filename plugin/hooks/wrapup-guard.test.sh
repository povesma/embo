#!/usr/bin/env bash
# wrapup-guard.test.sh — fixture tests for wrapup-guard.sh.
#
# Run: bash plugin/hooks/wrapup-guard.test.sh
#
# The PreToolUse hook refuses AskUserQuestion while the session phase is
# `wrapped_up` and stays silent otherwise. Each case points HOME and
# XDG_STATE_HOME at a temp dir so no real user state is touched.

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
HOOK="$HERE/wrapup-guard.sh"
STATE_BIN="$HERE/../bin/embo-session-state"
PASS=0
FAIL=0

report() {
  local ok="$1" name="$2" detail="${3:-}"
  if [ "$ok" = "yes" ]; then
    PASS=$((PASS + 1))
    printf 'ok   %s\n' "$name"
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL %s\n' "$name"
    [ -n "$detail" ] && printf '       %s\n' "$detail"
  fi
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

env_run() {
  HOME="$TMP/home" XDG_STATE_HOME="$TMP/home/.local/state" "$@"
}

writer() { env_run bash "$STATE_BIN" "$@" >/dev/null 2>&1; }

ask_input() {
  printf '{"session_id":"%s","hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":{"questions":[]}}' "$1"
}

run_hook() { printf '%s' "$1" | env_run bash "$HOOK"; }

expect_silent() {
  local name="$1" out="$2" code="$3"
  if [ -z "$out" ] && [ "$code" = "0" ]; then
    report yes "$name"
  else
    report no "$name" "exit=$code stdout=[$out]"
  fi
}

test_wrapped_up_denies() {
  writer baseline w1 startup
  writer start w1 sha feat/x '~/x'
  writer wrapup w1
  local out decision reason
  out="$(run_hook "$(ask_input w1)")"
  decision="$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // empty' 2>/dev/null)"
  reason="$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecisionReason // empty' 2>/dev/null)"
  if [ "$decision" = "deny" ] && printf '%s' "$reason" | grep -q 'SESSION WRAPPED UP'; then
    report yes "wrapped_up → AskUserQuestion denied, reason names the banner"
  else
    report no "wrapped_up → AskUserQuestion denied, reason names the banner" "stdout=[$out]"
  fi
}

test_other_phases_allow() {
  local out code
  writer baseline w2 startup
  out="$(run_hook "$(ask_input w2)")"; code=$?
  expect_silent "phase new → silent" "$out" "$code"

  writer start w2 sha feat/x '~/x'
  out="$(run_hook "$(ask_input w2)")"; code=$?
  expect_silent "phase started → silent" "$out" "$code"

  writer progress w2 4 5 git
  out="$(run_hook "$(ask_input w2)")"; code=$?
  expect_silent "phase wrapping_up (wrap-up commit question) → silent" "$out" "$code"
}

test_no_file_allows() {
  local out code
  out="$(run_hook "$(ask_input w-nofile)")"; code=$?
  expect_silent "no state file → silent" "$out" "$code"
}

test_bad_input_allows() {
  local out code
  out="$(printf '' | env_run bash "$HOOK")"; code=$?
  expect_silent "empty stdin → silent, exit 0" "$out" "$code"
  out="$(run_hook '{"tool_name":"AskUserQuestion"}')"; code=$?
  expect_silent "missing session_id → silent" "$out" "$code"
  out="$(run_hook "$(ask_input '../escape')")"; code=$?
  expect_silent "unsafe session_id → silent" "$out" "$code"
}

test_kill_switch() {
  writer baseline w3 startup
  writer wrapup w3
  local out code
  out="$(printf '%s' "$(ask_input w3)" | EMBO_CLOSING_CHECK=off env_run bash "$HOOK")"; code=$?
  expect_silent "EMBO_CLOSING_CHECK=off → silent even when wrapped_up" "$out" "$code"
}

test_registered_in_hooks_json() {
  local count
  count="$(jq '[.hooks.PreToolUse[] | select(.matcher == "AskUserQuestion")
                | .hooks[].command | select(test("wrapup-guard\\.sh"))] | length' \
            "$HERE/hooks.json" 2>/dev/null)"
  if [ "$count" = "1" ]; then
    report yes "registered once under PreToolUse with matcher AskUserQuestion"
  else
    report no "registered once under PreToolUse with matcher AskUserQuestion" "count=$count"
  fi
}

test_wrapped_up_denies
test_other_phases_allow
test_no_file_allows
test_bad_input_allows
test_kill_switch
test_registered_in_hooks_json

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = "0" ]
