#!/usr/bin/env bash
# closing-check.sh — Stop hook: refuse a turn that ends by offering the
# user a choice in prose, so the choice goes through the dialog tool.
#
# Also refuses a /embo:start summary that closes without the dialog.
# Refuses once (stop_hook_active lets the next ending through), never
# while background work is running, never a plain statement.
# When the session phase is `wrapped_up` (set by /embo:wrapup), it instead
# requires the SESSION WRAPPED UP banner and no choice at all.
# EMBO_CLOSING_CHECK=off makes it log-only. Logs every ending as NDJSON
# under .claude/embo_state/closing-check.log. Fails open (exit 0).

CLOSING_LOG="closing-check.log"

# --- ending_type <message> <running-background-count> ---
# -> waiting | prose-choice | statement. Only the last paragraph counts:
# a question earlier in the reply is not how the turn closes.
ending_type() {
  local msg="$1" running="${2:-0}" last tell_me=0
  if [ "$running" -gt 0 ] 2>/dev/null; then echo "waiting"; return; fi
  last="$(printf '%s\n' "$msg" | awk 'BEGIN{RS=""} {p=$0} END{print p}')"
  # "tell me (what|which|how)" offers a choice ("tell me which one"), but
  # also matches a request to report an observed result ("tell me what you
  # see") — not a choice. Exclude the report shape (false positive,
  # 2026-11-25: "Tell me what you see, and I will mark the tasks done").
  if printf '%s' "$last" | grep -Eiq "tell me (what|which|how)" \
    && ! printf '%s' "$last" | grep -Eiq "(you (see|observe|find|get)|what happened|the (result|output) (is|was))"; then
    tell_me=1
  fi
  if printf '%s' "$last" | sed -E 's/[*_`)[:space:]]+$//' | grep -q '?$' \
    || printf '%s\n' "$last" | grep -Eq '^[[:space:]]*[a-dA-D]\)[[:space:]]' \
    || [ "$tell_me" = 1 ] \
    || printf '%s' "$last" | grep -Eiq "(let me know|want me to|should I |shall I |would you like|or would you)"; then
    echo "prose-choice"
  else
    echo "statement"
  fi
}

# --- refusal_json <ending-type> <stop_hook_active> <on|off> ---
# Prints the Stop-hook block decision, or nothing to let the turn end.
refusal_json() {
  [ "$1" = "prose-choice" ] && [ "$2" != "true" ] && [ "$3" != "off" ] || return 0
  jq -nc '{decision:"block", reason:"This turn ends by offering the user a choice in prose. Put that choice in the AskUserQuestion tool instead (state the kind, a description on every option), then end the turn."}'
}

# --- wrapped_refusal_json <message> <ending-type> <stop_hook_active> <on|off> ---
# For a wrapped-up session: block an ending that lacks the banner or
# offers a choice. Never points to AskUserQuestion — wrapup-guard.sh
# refuses that tool in this phase.
wrapped_refusal_json() {
  [ "$3" != "true" ] && [ "$4" != "off" ] && [ "$2" != "waiting" ] || return 0
  case "$1" in
    *'SESSION WRAPPED UP'*) [ "$2" != "prose-choice" ] && return 0 ;;
  esac
  jq -nc '{decision:"block", reason:"This session is wrapped up. End the turn with the SESSION WRAPPED UP banner from /embo:wrapup Step 6 (last line: To continue: run /clear (or open a new session), then /embo:start.) and offer no next action: no question, no menu, nothing after the banner."}'
}

# --- session_phase <session_id> --- phase from the session-state wrapper
# next to this hook; empty when unknown.
session_phase() {
  local bin
  [ -n "$1" ] || return 0
  bin="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)/../bin/embo-session-state"
  [ -f "$bin" ] || return 0
  bash "$bin" phase "$1" 2>/dev/null || true
}

# --- session_mode <session_id> --- mode from the session-state wrapper
# next to this hook; empty when unknown.
session_mode() {
  local bin
  [ -n "$1" ] || return 0
  bin="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)/../bin/embo-session-state"
  [ -f "$bin" ] || return 0
  bash "$bin" mode "$1" 2>/dev/null || true
}

# --- is_start_summary <message> --- yes when the message names at least 4
# of the 6 section names the /embo:start summary fixes; else no.
is_start_summary() {
  local n=0 s
  for s in "project overview" "repository stats" "active tasks" \
    "recent activity" "recommended next task" "system status"; do
    printf '%s' "$1" | grep -Fiq "$s" && n=$((n+1))
  done
  [ "$n" -ge 4 ] && echo yes || echo no
}

# --- asked_this_turn <transcript-path> --- yes | no | unknown: whether an
# AskUserQuestion call follows the last real user message (not a tool
# result, not a meta entry).
asked_this_turn() {
  [ -n "$1" ] && [ -r "$1" ] || { echo unknown; return 0; }
  jq -rs '
    (to_entries
      | map(select(.value.message.role == "user"
          and (.value.isMeta // false) != true
          and ((.value.message.content | type) == "string"
            or ([.value.message.content[]? | select(.type == "tool_result")] | length) == 0)))
      | last | .key) as $k
    | if $k == null then "unknown"
      elif ([.[($k + 1):][] | select(.message.role == "assistant")
             | .message.content[]? | select(.type == "tool_use" and .name == "AskUserQuestion")]
            | length) > 0 then "yes"
      else "no" end' "$1" 2>/dev/null || echo unknown
}

# --- menu_refusal_json <message> <ending-type> <asked> <stop_hook_active> <on|off> ---
# Refuses a start summary that closes without the next-action dialog.
menu_refusal_json() {
  [ "$2" != "waiting" ] && [ "$3" = "no" ] && [ "$4" != "true" ] && [ "$5" != "off" ] || return 0
  [ "$(is_start_summary "$1")" = yes ] || return 0
  jq -nc '{decision:"block", reason:"This turn shows the /embo:start session summary but offers no next action. Close it with the AskUserQuestion menu the start command requires (the recommended task plus review critically / tell me what to do, a description on every option; no wrap-up option, since the session has just started), then end the turn."}'
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  set -uo pipefail
  trap 'exit 0' ERR

  INPUT="$(cat)"
  MSG="$(printf '%s' "$INPUT" | jq -r '.last_assistant_message // empty' 2>/dev/null)"
  CWD="$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null)"
  [ -n "$CWD" ] || CWD="$PWD"
  ACTIVE="$(printf '%s' "$INPUT" | jq -r '.stop_hook_active // false' 2>/dev/null)"
  RUNNING="$(printf '%s' "$INPUT" | jq -r '[.background_tasks[]? | select((.status // "running") | test("^(completed|failed|killed|stopped|cancelled)$") | not)] | length' 2>/dev/null)"

  SID="$(printf '%s' "$INPUT" | jq -r '.session_id // empty' 2>/dev/null)"
  PHASE="$(session_phase "$SID")"

  ENDING="$(ending_type "$MSG" "${RUNNING:-0}")"
  # No human can answer a dialog in a headless session: refuse nothing.
  if [ "${EMBO_HEADLESS:-}" = "1" ] || [ "$(session_mode "$SID")" = "headless" ]; then
    ENDING="headless"; DECISION=""
  elif [ "$PHASE" = "wrapped_up" ]; then
    DECISION="$(wrapped_refusal_json "$MSG" "$ENDING" "$ACTIVE" "${EMBO_CLOSING_CHECK:-on}")"
  else
    DECISION="$(refusal_json "$ENDING" "$ACTIVE" "${EMBO_CLOSING_CHECK:-on}")"
    if [ -z "$DECISION" ] && [ "$(is_start_summary "$MSG")" = yes ]; then
      TRANSCRIPT="$(printf '%s' "$INPUT" | jq -r '.transcript_path // empty' 2>/dev/null)"
      DECISION="$(menu_refusal_json "$MSG" "$ENDING" "$(asked_this_turn "$TRANSCRIPT")" "$ACTIVE" "${EMBO_CLOSING_CHECK:-on}")"
      [ -n "$DECISION" ] && ENDING="summary-no-menu"
    fi
  fi

  DIR="${EMBO_CLOSING_LOG_DIR:-$CWD/.claude/embo_state}"
  TS="$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo '')"
  REFUSED=false; [ -n "$DECISION" ] && REFUSED=true
  if mkdir -p "$DIR" 2>/dev/null; then
    jq -nc --arg ts "$TS" --arg type "$ENDING" --argjson refused "$REFUSED" --arg phase "$PHASE" \
      '{ts:$ts, type:$type, refused:$refused, phase:$phase}' >> "$DIR/$CLOSING_LOG" 2>/dev/null || true
  fi

  [ -n "$DECISION" ] && printf '%s\n' "$DECISION"
  exit 0
fi
