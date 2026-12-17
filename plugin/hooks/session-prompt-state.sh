#!/usr/bin/env bash
# session-prompt-state.sh — UserPromptSubmit hook that keeps the session
# phase honest when work resumes after a wrapup.
#
# Without this, a session that ran /embo:wrapup shows `✓` forever, even as
# the user keeps working. On the first real prompt after a wrapup the
# writer's `resume` form flips `wrapped_up` → `started`; on any other
# prompt it only touches `updated_at`. No state file → no-op (the
# SessionStart baseline should already have created one).
#
# It also names a session that begins with /embo:start after its project.
# Claude Code's generated title comes from the first prompt, so those
# sessions would all get nearly the same one.
#
# Input: JSON on stdin with session_id, prompt, cwd and, when a name is
# set, session_title.
# Output: the sessionTitle JSON on a first /embo:start, else nothing.
# Never fails the harness: any error exits 0.

set -u

# session_name <cwd> <session-id> — "<project>-<xx>", or
# "<project>-<worktree>-<xx>" in a linked worktree. The project is the
# main repository's folder, or the folder itself outside git. Same form as
# Claude Code's default names (lower case, dashes), which scripts rely on.
session_name() {
  local top common main name
  top="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)"
  common="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
  name="$(basename "${top:-$1}")"
  case "$common" in
    */.git)
      main="${common%/.git}"
      [ "$main" = "$top" ] || name="$(basename "$main")-$name" ;;
  esac
  jq -nr --arg n "$name" --arg x "${2:0:2}" '
    $n | ascii_downcase | gsub("[^\\p{L}\\p{N}]+"; "-") | gsub("^-|-$"; "")
    | if . == "" then "session-" + $x else . + "-" + $x end'
}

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

[ -x "$STATE_BIN" ] || exit 0

# A headless start records the mode before the model runs, so every
# later hook of this same turn (including Stop) already sees it.
PROMPT="$(printf '%s' "$INPUT" | jq -r '.prompt // ""' 2>/dev/null)"
PROMPT="${PROMPT#"${PROMPT%%[![:space:]]*}"}"
case "$PROMPT" in
  '/embo:start headless'|'/embo:start headless '*)
    bash "$STATE_BIN" mode "$SESSION_ID" headless >/dev/null 2>&1 ;;
esac

case "$PROMPT" in
  /embo:start|/embo:start[[:space:]]*)
    TITLE="$(printf '%s' "$INPUT" | jq -r '.session_title // ""' 2>/dev/null)"
    CWD="$(printf '%s' "$INPUT" | jq -r '.cwd // ""' 2>/dev/null)"
    # The input does not say who chose the name. One that equals the last
    # title Claude Code generated was not the user's, so it may go.
    LOG="$(printf '%s' "$INPUT" | jq -r '.transcript_path // ""' 2>/dev/null)"
    if [ -n "$TITLE" ] && [ -f "$LOG" ]; then
      GENERATED="$(grep -F '"type":"ai-title"' "$LOG" 2>/dev/null | tail -n 1 | jq -r '.aiTitle // ""' 2>/dev/null)"
      [ "$TITLE" = "$GENERATED" ] && TITLE=""
    fi
    if [ -z "$TITLE" ] && [ -n "$CWD" ] \
       && [ "$(bash "$STATE_BIN" phase "$SESSION_ID" 2>/dev/null)" = new ]; then
      jq -nc --arg t "$(session_name "$CWD" "$SESSION_ID")" \
        '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", sessionTitle: $t}}'
    fi ;;
esac

# The writer rejects an unsafe id with a non-zero exit; swallow it.
bash "$STATE_BIN" resume "$SESSION_ID" >/dev/null 2>&1 || exit 0

exit 0
