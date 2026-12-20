#!/usr/bin/env bash
# Tests for closing-check.sh (no framework, zero model calls).
# Run: bash plugin/hooks/closing-check.test.sh

set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
source "$HERE/closing-check.sh"

PASS=0
FAIL=0
assert_eq() {
  local d="$1" e="$2" a="$3"
  if [ "$e" = "$a" ]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1));
    printf 'FAIL: %s\n  expected: [%s]\n  actual:   [%s]\n' "$d" "$e" "$a"; fi
}

# ---- ending_type ----
assert_eq "end: closing question" "prose-choice" \
  "$(ending_type $'Tests pass.\n\nWant me to push the branch now?' 0)"
assert_eq "end: bold closing question" "prose-choice" \
  "$(ending_type $'Done.\n\n**Should I merge it?**' 0)"
assert_eq "end: lettered options" "prose-choice" \
  "$(ending_type $'Two ways forward:\n\na) Merge now — fast\nb) Wait for review — safer' 0)"
assert_eq "end: tell me which" "prose-choice" \
  "$(ending_type $'Here is the summary.\n\nTell me which one to start with.' 0)"
assert_eq "end: tell me what you'd like" "prose-choice" \
  "$(ending_type $'Here is the summary.\n\nTell me what you would like to do next.' 0)"
assert_eq "end: let me know" "prose-choice" \
  "$(ending_type $'Report above.\n\nLet me know how you want to proceed.' 0)"
assert_eq "end: tell me what you see (false positive, 2026-11-25)" "statement" \
  "$(ending_type $'I ran the test.\n\nTell me what you see, and I will mark the tasks done.' 0)"
assert_eq "end: tell me what happened (observation request)" "statement" \
  "$(ending_type $'Deployed.\n\nTell me what happened on your end.' 0)"
assert_eq "end: plain statement" "statement" \
  "$(ending_type $'The branch is pushed and CI is green.' 0)"
assert_eq "end: numbered report, no question" "statement" \
  "$(ending_type $'Status:\n\n1. Docs amended\n2. Tests written' 0)"
assert_eq "end: question earlier, statement last" "statement" \
  "$(ending_type $'Is it inference? No, it came from the docs.\n\nThe docs are amended.' 0)"
assert_eq "end: question while background runs" "waiting" \
  "$(ending_type $'Scout is running.\n\nShall I wait?' 1)"
assert_eq "end: empty message" "statement" "$(ending_type '' 0)"
ANSWER=$'Objection-check: n/a.\n\nThe release can hold two items.\n\n1. Faster correction hook: done.\n2. Question-box rule: open.'
assert_eq "end: answer to a user question, no box" "statement" "$(ending_type "$ANSWER" 0)"

# ---- refusal_json ----
assert_eq "refuse: prose-choice" "block" \
  "$(refusal_json prose-choice false on | jq -r '.decision')"
assert_eq "refuse: reason names the dialog tool" "yes" \
  "$(refusal_json prose-choice false on | jq -r '.reason' | grep -q AskUserQuestion && echo yes || echo no)"
assert_eq "refuse: not after a refusal" "" "$(refusal_json prose-choice true on)"
assert_eq "refuse: switched off" "" "$(refusal_json prose-choice false off)"
assert_eq "refuse: statement passes" "" "$(refusal_json statement false on)"
assert_eq "refuse: waiting passes" "" "$(refusal_json waiting false on)"

# ---- start summary without a menu ----
SUMMARY=$'## Session start\n\n| Section | Content |\n|---|---|\n| Project overview | A web site. |\n| Repository stats | 458 files. |\n| Active tasks | 009, 015. |\n| Recent activity | Clean tree. |\n| Recommended next task | 009 subtask 6.3. |\n| System status | RLM ready. |\n\nDecide-check: decide — showing the digest now.'
assert_eq "summary: start summary detected" "yes" "$(is_start_summary "$SUMMARY")"
assert_eq "summary: plain answer is not one" "no" "$(is_start_summary 'The branch is pushed.')"
assert_eq "summary: one section name is not enough" "no" \
  "$(is_start_summary 'System status is fine; the recent activity is a merge.')"
assert_eq "answer: ends with no box and is not sent back" "" \
  "$(refusal_json "$(ending_type "$ANSWER" 0)" false on)$(menu_refusal_json "$ANSWER" statement no false on)"

_TX="$(mktemp -d)"
tx_prompt() { jq -nc --arg t "$2" '{type:"user", message:{role:"user", content:$t}}' >> "$1"; }
tx_prompt_blocks() { jq -nc --arg t "$2" '{type:"user", message:{role:"user", content:[{type:"text", text:$t}]}}' >> "$1"; }
tx_meta() { jq -nc --arg t "$2" '{type:"user", isMeta:true, message:{role:"user", content:$t}}' >> "$1"; }
tx_text() { jq -nc --arg t "$2" '{type:"assistant", message:{role:"assistant", content:[{type:"text", text:$t}]}}' >> "$1"; }
tx_tool() { jq -nc --arg n "$2" '{type:"assistant", message:{role:"assistant", content:[{type:"tool_use", id:"t1", name:$n, input:{}}]}}' >> "$1"; }
tx_result() { jq -nc '{type:"user", message:{role:"user", content:[{type:"tool_result", tool_use_id:"t1", content:"ok"}]}}' >> "$1"; }

T1="$_TX/no-ask.jsonl"; tx_prompt "$T1" "/embo:start"; tx_tool "$T1" Bash; tx_result "$T1"; tx_text "$T1" "summary"
assert_eq "asked: no dialog this turn" "no" "$(asked_this_turn "$T1")"
T2="$_TX/ask.jsonl"; tx_prompt "$T2" "/embo:start"; tx_tool "$T2" AskUserQuestion; tx_result "$T2"; tx_text "$T2" "ok"
assert_eq "asked: dialog this turn" "yes" "$(asked_this_turn "$T2")"
T3="$_TX/old-ask.jsonl"; tx_prompt "$T3" "first"; tx_tool "$T3" AskUserQuestion; tx_result "$T3"
tx_prompt_blocks "$T3" "scout finished"; tx_text "$T3" "summary"
assert_eq "asked: a dialog in an earlier turn does not count" "no" "$(asked_this_turn "$T3")"
T4="$_TX/meta.jsonl"; tx_prompt "$T4" "/embo:start"; tx_tool "$T4" AskUserQuestion; tx_result "$T4"
tx_meta "$T4" "reminder"; tx_text "$T4" "ok"
assert_eq "asked: a meta entry is not a turn boundary" "yes" "$(asked_this_turn "$T4")"
assert_eq "asked: missing log is unknown" "unknown" "$(asked_this_turn "$_TX/none.jsonl")"
assert_eq "asked: no path is unknown" "unknown" "$(asked_this_turn '')"

assert_eq "menu: summary without dialog refused" "block" \
  "$(menu_refusal_json "$SUMMARY" statement no false on | jq -r '.decision')"
assert_eq "menu: reason names the dialog tool" "yes" \
  "$(menu_refusal_json "$SUMMARY" statement no false on | jq -r '.reason' | grep -q AskUserQuestion && echo yes || echo no)"
assert_eq "menu: summary with dialog passes" "" "$(menu_refusal_json "$SUMMARY" statement yes false on)"
assert_eq "menu: unknown log passes" "" "$(menu_refusal_json "$SUMMARY" statement unknown false on)"
assert_eq "menu: plain answer passes" "" "$(menu_refusal_json 'Done.' statement no false on)"
assert_eq "menu: not after a refusal" "" "$(menu_refusal_json "$SUMMARY" statement no true on)"
assert_eq "menu: switched off" "" "$(menu_refusal_json "$SUMMARY" statement no false off)"
assert_eq "menu: waiting passes" "" "$(menu_refusal_json "$SUMMARY" waiting no false on)"

# ---- end-to-end via stdin ----
_T="$(mktemp -d)"; export EMBO_CLOSING_LOG_DIR="$_T/state"
LOG="$EMBO_CLOSING_LOG_DIR/closing-check.log"

EV5="$(jq -nc --arg m "$SUMMARY" --arg cwd "$_T" --arg tp "$T1" \
  '{last_assistant_message:$m, cwd:$cwd, transcript_path:$tp, stop_hook_active:false, background_tasks:[]}')"
assert_eq "e2e: summary without menu refused" "block" \
  "$(printf '%s' "$EV5" | bash "$HERE/closing-check.sh" | jq -r '.decision' 2>/dev/null)"
assert_eq "e2e: summary refusal logged" "summary-no-menu" "$(tail -1 "$LOG" | jq -r '.type')"
EV6="$(jq -nc --arg m "$SUMMARY" --arg cwd "$_T" --arg tp "$T2" \
  '{last_assistant_message:$m, cwd:$cwd, transcript_path:$tp, stop_hook_active:false, background_tasks:[]}')"
assert_eq "e2e: summary with menu passes" "" "$(printf '%s' "$EV6" | bash "$HERE/closing-check.sh")"

EV1="$(jq -nc --arg m $'All set.\n\nWant me to commit?' --arg cwd "$_T" \
  '{last_assistant_message:$m, cwd:$cwd, stop_hook_active:false, background_tasks:[]}')"
OUT1="$(printf '%s' "$EV1" | bash "$HERE/closing-check.sh")"
assert_eq "e2e: refused" "block" "$(printf '%s' "$OUT1" | jq -r '.decision' 2>/dev/null)"
assert_eq "e2e: ending logged" "prose-choice" "$(tail -1 "$LOG" | jq -r '.type')"
assert_eq "e2e: refusal logged" "true" "$(tail -1 "$LOG" | jq -r '.refused')"

EV2="$(jq -nc --arg m 'Shall I wait?' --arg cwd "$_T" \
  '{last_assistant_message:$m, cwd:$cwd, stop_hook_active:false, background_tasks:[{id:"a",type:"subagent",status:"running"}]}')"
assert_eq "e2e: waiting not refused" "" "$(printf '%s' "$EV2" | bash "$HERE/closing-check.sh")"

EV3="$(jq -nc --arg m 'Want me to commit?' --arg cwd "$_T" \
  '{last_assistant_message:$m, cwd:$cwd, stop_hook_active:true, background_tasks:[]}')"
assert_eq "e2e: stop_hook_active passes" "" "$(printf '%s' "$EV3" | bash "$HERE/closing-check.sh")"

assert_eq "e2e: switched off passes" "" \
  "$(printf '%s' "$EV1" | EMBO_CLOSING_CHECK=off bash "$HERE/closing-check.sh")"
assert_eq "e2e: switched off still logs" "false" "$(tail -1 "$LOG" | jq -r '.refused')"

assert_eq "e2e: bad input exits 0 silently" "0:" \
  "$(OUT="$(printf 'not json' | bash "$HERE/closing-check.sh")"; echo "$?:$OUT")"

# ---- wrapped-up session: banner required, no choice offered ----
BANNER=$'Report: docs updated.\n\n════════ SESSION WRAPPED UP ════════\nNothing more runs in this session.\nCarried to the next session:\n- none\nTo continue: run /clear (or open a new session), then /embo:start.'
NO_BANNER=$'Wrapup complete. Statusline shows the check mark.'
BANNER_THEN_MENU="$BANNER"$'\n\nWant me to rerun the build now?'

assert_eq "wrapped: banner passes" "" \
  "$(wrapped_refusal_json "$BANNER" "$(ending_type "$BANNER" 0)" false on)"
assert_eq "wrapped: no banner refused" "block" \
  "$(wrapped_refusal_json "$NO_BANNER" statement false on | jq -r '.decision')"
assert_eq "wrapped: banner then prose choice refused" "block" \
  "$(wrapped_refusal_json "$BANNER_THEN_MENU" "$(ending_type "$BANNER_THEN_MENU" 0)" false on | jq -r '.decision')"
assert_eq "wrapped: reason names the banner, not the dialog tool" "yes:no" \
  "$(R="$(wrapped_refusal_json "$NO_BANNER" statement false on | jq -r '.reason')";
     printf '%s' "$R" | grep -q 'SESSION WRAPPED UP' && printf yes || printf no; printf ':';
     printf '%s' "$R" | grep -q 'Put that choice in the AskUserQuestion' && printf yes || printf no)"
assert_eq "wrapped: not after a refusal" "" "$(wrapped_refusal_json "$NO_BANNER" statement true on)"
assert_eq "wrapped: switched off" "" "$(wrapped_refusal_json "$NO_BANNER" statement false off)"
assert_eq "wrapped: background work running passes" "" "$(wrapped_refusal_json "$NO_BANNER" waiting false on)"

export HOME="$_T/home" XDG_STATE_HOME="$_T/home/.local/state"
STATE_BIN="$HERE/../bin/embo-session-state"
bash "$STATE_BIN" baseline wsess startup >/dev/null 2>&1
bash "$STATE_BIN" wrapup wsess >/dev/null 2>&1
bash "$STATE_BIN" baseline ssess startup >/dev/null 2>&1
bash "$STATE_BIN" start ssess sha feat/x '~/x' >/dev/null 2>&1

ev() { jq -nc --arg m "$1" --arg cwd "$_T" --arg sid "$2" \
  '{session_id:$sid, last_assistant_message:$m, cwd:$cwd, stop_hook_active:false, background_tasks:[]}'; }

assert_eq "e2e wrapped: no banner refused" "block" \
  "$(ev "$NO_BANNER" wsess | bash "$HERE/closing-check.sh" | jq -r '.decision' 2>/dev/null)"
assert_eq "e2e wrapped: phase logged" "wrapped_up" "$(tail -1 "$LOG" | jq -r '.phase')"
assert_eq "e2e wrapped: banner passes" "" "$(ev "$BANNER" wsess | bash "$HERE/closing-check.sh")"
assert_eq "e2e started: plain statement still passes" "" \
  "$(ev "$NO_BANNER" ssess | bash "$HERE/closing-check.sh")"
assert_eq "e2e started: prose choice still refused with the dialog-tool reason" "yes" \
  "$(ev 'Want me to commit?' ssess | bash "$HERE/closing-check.sh" | jq -r '.reason' | grep -q AskUserQuestion && echo yes || echo no)"
assert_eq "e2e no state file: prose choice refused as before" "block" \
  "$(ev 'Want me to commit?' nosess | bash "$HERE/closing-check.sh" | jq -r '.decision' 2>/dev/null)"

# ---- headless session: no human to answer, nothing refused ----
bash "$STATE_BIN" baseline hsess startup >/dev/null 2>&1
bash "$STATE_BIN" mode hsess headless >/dev/null 2>&1
assert_eq "e2e headless: prose choice passes" "" \
  "$(ev 'Want me to commit?' hsess | bash "$HERE/closing-check.sh")"
assert_eq "e2e headless: ending logged as headless" "headless" "$(tail -1 "$LOG" | jq -r '.type')"
assert_eq "e2e headless: start summary without menu passes" "" \
  "$(ev "$SUMMARY" hsess | bash "$HERE/closing-check.sh")"
assert_eq "e2e EMBO_HEADLESS=1: prose choice passes without session state" "" \
  "$(ev 'Want me to commit?' nosess | EMBO_HEADLESS=1 bash "$HERE/closing-check.sh")"

unset EMBO_CLOSING_LOG_DIR
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
