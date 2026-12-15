#!/usr/bin/env bash
# wrapup-guard.sh — PreToolUse hook (matcher AskUserQuestion): once
# /embo:wrapup has set the session phase to `wrapped_up`, refuse any
# AskUserQuestion, so the wrap-up turn ends with its banner instead of a
# "what next?" menu. The phase flips back to `started` on the user's next
# prompt (session-prompt-state.sh), so this only covers the wrap-up turn.
#
# Input: PreToolUse JSON on stdin (session_id). Output: deny JSON, or
# nothing. EMBO_CLOSING_CHECK=off disables it. Fails open (exit 0).

set -u

[ "${EMBO_CLOSING_CHECK:-on}" = "off" ] && exit 0

INPUT="$(cat 2>/dev/null || true)"
[ -n "$INPUT" ] || exit 0

SESSION_ID="$(printf '%s' "$INPUT" | jq -r '.session_id // ""' 2>/dev/null)" || exit 0
[ -n "$SESSION_ID" ] || exit 0

src="${BASH_SOURCE[0]}"
while [ -h "$src" ]; do
  dir="$(cd -P "$(dirname "$src")" >/dev/null 2>&1 && pwd)"
  src="$(readlink "$src")"
  case "$src" in /*) ;; *) src="$dir/$src" ;; esac
done
hook_dir="$(cd -P "$(dirname "$src")" >/dev/null 2>&1 && pwd)"
STATE_BIN="$hook_dir/../bin/embo-session-state"
[ -f "$STATE_BIN" ] || exit 0

PHASE="$(bash "$STATE_BIN" phase "$SESSION_ID" 2>/dev/null)" || exit 0
[ "$PHASE" = "wrapped_up" ] || exit 0

jq -nc --arg r "This session is wrapped up. Do not offer a next action. End the turn with the SESSION WRAPPED UP banner from /embo:wrapup Step 6, whose last line tells the user to run /clear (or open a new session), then /embo:start." \
  '{hookSpecificOutput:{hookEventName:"PreToolUse", permissionDecision:"deny", permissionDecisionReason:$r}}' 2>/dev/null
exit 0
