#!/usr/bin/env bash
# capture-correction.sh - hook script that records "[correction]"
# markers emitted by the model to a project-local
# .claude/corrections.jsonl file.
#
# Wired via plugin/hooks/hooks.json to both PostToolUse (primary,
# catches mid-turn markers before any interrupt) and Stop (final
# sweep at end-of-turn). Idempotent: a rule already in the JSONL file
# is not recorded again.
#
# It runs after every tool call, so the transcript is read in ONE jq
# process. Never start a process per transcript line: that took 18
# seconds per tool call in a 1,800-line session.
#
# Input: JSON on stdin with transcript_path, session_id and
# hook_event_name.
#
# Never fails the harness. Any error (missing transcript, bad JSON,
# missing tools) exits 0 after logging to stderr.

set -u

log_err() { printf '[capture-correction] %s\n' "$*" >&2; }

# Portable sha256: prefer shasum (macOS default), then sha256sum.
sha256_of() {
  if command -v shasum >/dev/null 2>&1; then
    printf '%s' "$1" | shasum -a 256 | awk '{print $1}'
  elif command -v sha256sum >/dev/null 2>&1; then
    printf '%s' "$1" | sha256sum | awk '{print $1}'
  else
    log_err "no sha256 tool available (shasum / sha256sum)"
    printf ''
  fi
}

{
  IFS= read -r TRANSCRIPT_PATH
  IFS= read -r SESSION_ID
  IFS= read -r EVENT_NAME
} <<EOF
$(jq -r '.transcript_path // "", .session_id // "unknown", .hook_event_name // "unknown"' 2>/dev/null)
EOF

# Missing transcript (or empty or unparseable stdin) is a no-op.
if [ -z "$TRANSCRIPT_PATH" ] || [ ! -f "$TRANSCRIPT_PATH" ]; then
  exit 0
fi

# Resolve .claude to the MAIN working tree so a correction emitted from
# inside a git worktree is recorded once, in the shared location — not in
# the worktree's own .claude/ (which vanishes when the worktree is
# removed). --git-common-dir points at the main tree's .git from any
# worktree; its parent is the main root. Absolute form so the parent is
# meaningful. Falls back to CWD-relative .claude outside a git repo.
resolve_claude_dir() {
  local common
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
  [ -n "$common" ] || { printf '.claude'; return; }
  printf '%s/.claude' "$(dirname "$common")"
}

OUT_DIR="$(resolve_claude_dir)"
OUT_FILE="$OUT_DIR/corrections.jsonl"
mkdir -p "$OUT_DIR" 2>/dev/null || {
  log_err "cannot create $OUT_DIR in $(pwd)"
  exit 0
}
touch "$OUT_FILE" 2>/dev/null || {
  log_err "cannot create $OUT_FILE"
  exit 0
}

# Print one JSON pair [source_type, rule] per rule not saved yet.
#
# acknowledgment: an assistant text line that STARTS with
#   "[correction] ". The start-of-line anchor is load-bearing: it keeps
#   prose, examples and quoted mentions of the marker out.
# rejection_unacknowledged: the note the user typed when rejecting a
#   tool call, when no acknowledgment follows it before the next typed
#   prompt. With one, the model already condensed the note.
#
# Unparseable lines are skipped.
new_rules() {
  jq -nRc --rawfile saved "$OUT_FILE" '
    def note_start: "To tell you how to proceed, the user said:\\n";

    def event:
      if .role == "assistant" then
        [ .content[] | select(.type == "text") | .text | split("\n")[]
          | select(startswith("[correction] ")) | .[13:]
          | gsub("[ \t]+"; " ") | gsub("^ | $"; "") ]
        | select(length > 0) | {ack: .}
      elif .role == "user" then
        ([ .content[] | select(.type == "tool_result") ][0]) as $result
        | if $result == null then {prompt: true}
          elif ($result.is_error // false)
               and ($result.content | type == "string" and test(note_start))
          then {note: ($result.content | sub("^.*" + note_start; "") | sub("\n+$"; ""))}
          else empty end
      else empty end;

    reduce (inputs | fromjson? | .message? | objects
            | select(.content | type == "array") | try event catch empty) as $e
      ({acks: [], notes: [], open: []};
       if $e.ack then .acks += $e.ack | .open = []
       elif $e.note then .open += [$e.note]
       else .notes += .open | .open = [] end)
    | [(.acks[] | ["acknowledgment", .]),
       ((.notes + .open)[] | ["rejection_unacknowledged", .])] as $found
    | (reduce ($saved | split("\n")[] | fromjson? | .rule? | strings) as $r
        ({}; .[$r] = true)) as $known
    | foreach $found[] as $f ({known: $known};
        .new = (($f[1] != "") and (.known[$f[1]] | not))
        | .known[$f[1]] = true;
        select(.new) | $f)
  ' "$TRANSCRIPT_PATH" 2>/dev/null
}

new_rules | while IFS= read -r pair; do
  rule="$(printf '%s' "$pair" | jq -r '.[1]')"
  hash_hex="$(sha256_of "$rule")"
  [ -n "$hash_hex" ] || continue
  printf '%s' "$pair" | jq -c \
    --arg ts "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" \
    --arg sid "$SESSION_ID" \
    --arg hash "$hash_hex" \
    --arg src "$EVENT_NAME" \
    '{ts: $ts, session_id: $sid, rule: .[1], hash: $hash, source: $src, source_type: .[0]}' \
    >> "$OUT_FILE"
done

exit 0
