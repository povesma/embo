#!/usr/bin/env bash
# Plain-Bash unit tests for statusline.sh's embo_state_segment (no framework).
# Run: bash plugin/statusline.test.sh
# Exits non-zero if any assertion fails.
#
# Sources statusline.sh in library mode (STATUSLINE_LIB_ONLY=1 skips the
# main render body) and drives embo_state_segment against a temp HOME.
# Asserts the phase→label mapping, degrade cases, and that no git runs.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATUSLINE="$HERE/statusline.sh"
STATE_BIN="$HERE/bin/embo-session-state"

PASS=0
FAIL=0

assert_eq() {
  local desc="$1" exp="$2" act="$3"
  if [ "$exp" = "$act" ]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL: %s\n  expected: [%s]\n  actual:   [%s]\n' "$desc" "$exp" "$act"
  fi
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export XDG_STATE_HOME="$TMP/home/.local/state"
export XDG_CONFIG_HOME="$TMP/home/.config"

# Source the statusline in library mode so only its functions load.
STATUSLINE_LIB_ONLY=1 source "$STATUSLINE"

writer() { bash "$STATE_BIN" "$@"; }

# Strip ANSI colour codes so assertions compare the visible text only.
plain() { printf '%s' "$1" | sed $'s/\033\\[[0-9;]*m//g'; }

# Call the segment for a session id (passed as its single argument).
seg() { plain "$(embo_state_segment "$1")"; }

test_ctx_unknown_before_first_reply() {
  assert_eq "current_usage null → ctx —" "ctx —" \
    "$(plain "$(ctx_usage_text '{"context_window":{"current_usage":null,"used_percentage":null,"context_window_size":200000}}')")"
  assert_eq "no context_window at all → ctx —" "ctx —" \
    "$(plain "$(ctx_usage_text '{}')")"
  assert_eq "all-zero usage (after /compact) → ctx —" "ctx —" \
    "$(plain "$(ctx_usage_text '{"context_window":{"current_usage":{"input_tokens":0,"cache_creation_input_tokens":0,"cache_read_input_tokens":0},"used_percentage":0}}')")"
}

test_ctx_known_after_reply() {
  assert_eq "usage present → ctx N%" "ctx 24%" \
    "$(plain "$(ctx_usage_text '{"context_window":{"current_usage":{"input_tokens":700,"cache_creation_input_tokens":0,"cache_read_input_tokens":47000},"used_percentage":24.4}}')")"
}

test_render_before_first_reply() {
  local out
  out="$(plain "$(printf '%s' '{"session_id":"render-check","model":{"display_name":"Sonnet 4.6"},"workspace":{"current_dir":"."},"cost":{"total_cost_usd":0},"context_window":{"current_usage":null,"used_percentage":null,"context_window_size":200000}}' \
    | bash "$STATUSLINE" 2>/dev/null)")"
  printf '%s\n' "$out" | grep -q 'ctx —' \
    && assert_eq "full render before first reply shows ctx —" yes yes \
    || assert_eq "full render before first reply shows ctx —" yes "no: [$out]"
  printf '%s\n' "$out" | grep -q '—/200K' \
    && assert_eq "full render before first reply shows —/200K tokens" yes yes \
    || assert_eq "full render before first reply shows —/200K tokens" yes "no: [$out]"
}

test_no_file_is_not_started() {
  assert_eq "no state file → embo:○" "embo:○" "$(seg nofile-sid)"
}

test_phase_new_is_not_started() {
  writer baseline s-new startup >/dev/null 2>&1
  assert_eq "phase new → embo:○" "embo:○" "$(seg s-new)"
}

test_phase_wrapping_up_shows_progress() {
  writer baseline s-wr startup >/dev/null 2>&1
  writer progress s-wr 2 5 untracked >/dev/null 2>&1
  assert_eq "phase wrapping_up → embo:wrapup 2/5 untracked" \
    "embo:wrapup 2/5 untracked" "$(seg s-wr)"
}

# Write a raw state file, bypassing the writer's validation.
raw_state() {
  local sid="$1" json="$2" path
  writer baseline "$sid" startup >/dev/null 2>&1
  path="$(writer path "$sid")"
  printf '%s\n' "$json" > "$path"
}

test_unknown_phase_is_question() {
  raw_state s-unk '{"schema":1,"phase":"exploded"}'
  assert_eq "unknown phase → embo:?" "embo:?" "$(seg s-unk)"
}

test_wrapping_up_bad_progress_is_question() {
  raw_state s-np '{"schema":1,"phase":"wrapping_up"}'
  assert_eq "wrapping_up without progress → embo:?" "embo:?" "$(seg s-np)"
  raw_state s-esc '{"schema":1,"phase":"wrapping_up","progress":{"step":1,"total":5,"label":"\u001b[31mx"}}'
  assert_eq "wrapping_up with an escape-code label → embo:?" "embo:?" "$(seg s-esc)"
  raw_state s-str '{"schema":1,"phase":"wrapping_up","progress":{"step":"1;rm","total":5,"label":"git"}}'
  assert_eq "wrapping_up with a non-integer step → embo:?" "embo:?" "$(seg s-str)"
  raw_state s-up '{"schema":1,"phase":"wrapping_up","progress":{"step":1,"total":5,"label":"Bad"}}'
  assert_eq "wrapping_up with an uppercase label → embo:? (locale-proof)" "embo:?" "$(seg s-up)"
  raw_state s-z '{"schema":1,"phase":"wrapping_up","progress":{"step":0,"total":5,"label":"git"}}'
  assert_eq "wrapping_up with step 0 → embo:?" "embo:?" "$(seg s-z)"
  raw_state s-gt '{"schema":1,"phase":"wrapping_up","progress":{"step":6,"total":5,"label":"git"}}'
  assert_eq "wrapping_up with step > total → embo:?" "embo:?" "$(seg s-gt)"
  raw_state s-big '{"schema":1,"phase":"wrapping_up","progress":{"step":"18446744073709551617","total":"18446744073709551618","label":"git"}}'
  assert_eq "wrapping_up with an oversized step → embo:?" "embo:?" "$(seg s-big)"
}

test_phase_with_newline_is_question() {
  raw_state s-nl '{"schema":1,"phase":"started\nx"}'
  assert_eq "phase with a newline → embo:?" "embo:?" "$(seg s-nl)"
  raw_state s-nl2 '{"schema":1,"phase":"wrapping_up","progress":{"step":1,"total":5,"label":"git\nx"}}'
  assert_eq "label with a newline → embo:?" "embo:?" "$(seg s-nl2)"
}

test_phase_started_is_play() {
  writer baseline s-run startup >/dev/null 2>&1
  writer start s-run sha feat/x '~/x' >/dev/null 2>&1
  assert_eq "phase started → embo:▶" "embo:▶" "$(seg s-run)"
}

test_phase_wrapped_up_is_check() {
  writer baseline s-done startup >/dev/null 2>&1
  writer start s-done sha feat/y '~/y' >/dev/null 2>&1
  writer wrapup s-done >/dev/null 2>&1
  assert_eq "phase wrapped_up → embo:✓" "embo:✓" "$(seg s-done)"
}

test_corrupt_file_is_question() {
  writer baseline s-bad startup >/dev/null 2>&1
  local path
  path="$(writer path s-bad)"
  printf 'not json{' > "$path"
  assert_eq "corrupt file → embo:?" "embo:?" "$(seg s-bad)"
}

test_empty_id_is_question() {
  assert_eq "empty session id → embo:?" "embo:?" "$(seg '')"
}

test_unsafe_id_is_question() {
  assert_eq "unsafe session id → embo:?" "embo:?" "$(seg '../escape')"
}

test_no_git_invoked() {
  # Shadow `git` with a stub that records any call; the segment must not
  # invoke it. Run from inside a real repo to make a git call tempting.
  local repo stub
  repo="$TMP/repo"; mkdir -p "$repo"; git -C "$repo" init -q
  stub="$TMP/bin"; mkdir -p "$stub"
  printf '#!/usr/bin/env bash\ntouch "%s/git-was-called"\n' "$TMP" > "$stub/git"
  chmod +x "$stub/git"
  writer baseline s-git startup >/dev/null 2>&1
  writer start s-git sha feat/g '~/g' >/dev/null 2>&1
  rm -f "$TMP/git-was-called"
  ( cd "$repo" && PATH="$stub:$PATH" embo_state_segment s-git >/dev/null 2>&1 )
  assert_eq "segment invokes no git" "false" \
    "$([ -f "$TMP/git-was-called" ] && echo true || echo false)"
}

# ---- save_cc_stdin: raw Claude Code stdin JSON → <id>.cc.json (<session-monitor> contract) ----

cc_path() {
    printf '%s/embo/session-state/%s.cc.json' "$XDG_STATE_HOME" "$1"
}

test_cc_writes_raw_json() {
    local blob='{"session_id":"cc1","model":{"display_name":"Opus 4.8"},"cost":{"total_cost_usd":0.5}}'
    save_cc_stdin "$blob" cc1
    local path
    path="$(cc_path cc1)"
    assert_eq "cc file is written" "true" \
        "$([ -f "$path" ] && echo true || echo false)"
    assert_eq "cc file is the raw blob, unchanged" "$blob" "$(cat "$path")"
}

test_cc_file_is_valid_json() {
    local blob='{"session_id":"cc2","model":{"display_name":"X"}}'
    save_cc_stdin "$blob" cc2
    assert_eq "cc file parses as JSON" "true" \
        "$(jq -e . "$(cc_path cc2)" >/dev/null 2>&1 && echo true || echo false)"
}

test_cc_no_tmp_left() {
    save_cc_stdin '{"session_id":"cc3"}' cc3
    local dir count
    dir="$(dirname "$(cc_path cc3)")"
    count="$(find "$dir" -name '*.cc.tmp*' 2>/dev/null | wc -l | tr -d ' ')"
    assert_eq "no cc temp file left behind" "0" "$count"
}

test_cc_unsafe_id_writes_nothing() {
    save_cc_stdin '{"x":1}' '../escape'
    assert_eq "unsafe id → no cc file escapes the dir" "false" \
        "$([ -f "$XDG_STATE_HOME/embo/session-state/../escape.cc.json" ] && echo true || echo false)"
}

test_cc_empty_id_is_noop() {
    save_cc_stdin '{"x":1}' ''
    assert_eq "empty id → save_cc_stdin exits 0 (no crash)" "0" "$?"
}

test_cc_off_flag_stops_the_write() {
    mkdir -p "$XDG_CONFIG_HOME/embo"
    : > "$XDG_CONFIG_HOME/embo/statusline-data-off"
    save_cc_stdin '{"session_id":"cc5"}' cc5
    assert_eq "off flag present → no cc file written" "false" \
        "$([ -f "$(cc_path cc5)" ] && echo true || echo false)"
    rm -f "$XDG_CONFIG_HOME/embo/statusline-data-off"
    save_cc_stdin '{"session_id":"cc5"}' cc5
    assert_eq "off flag removed → cc file written again (on by default)" "true" \
        "$([ -f "$(cc_path cc5)" ] && echo true || echo false)"
}

test_cc_off_flag_falls_back_to_home_config() {
    mkdir -p "$HOME/.config/embo"
    : > "$HOME/.config/embo/statusline-data-off"
    ( unset XDG_CONFIG_HOME; save_cc_stdin '{"session_id":"cc6"}' cc6 )
    assert_eq "off flag under \$HOME/.config when XDG_CONFIG_HOME unset → no write" "false" \
        "$([ -f "$(cc_path cc6)" ] && echo true || echo false)"
    rm -f "$HOME/.config/embo/statusline-data-off"
}

test_cc_empty_blob_is_noop() {
    save_cc_stdin '' cc4
    assert_eq "empty blob → no cc file written" "false" \
        "$([ -f "$(cc_path cc4)" ] && echo true || echo false)"
}

test_ctx_unknown_before_first_reply
test_ctx_known_after_reply
test_render_before_first_reply
test_no_file_is_not_started
test_phase_new_is_not_started
test_phase_wrapping_up_shows_progress
test_unknown_phase_is_question
test_wrapping_up_bad_progress_is_question
test_phase_with_newline_is_question
test_phase_started_is_play
test_phase_wrapped_up_is_check
test_corrupt_file_is_question
test_empty_id_is_question
test_unsafe_id_is_question
test_no_git_invoked
test_cc_writes_raw_json
test_cc_file_is_valid_json
test_cc_no_tmp_left
test_cc_unsafe_id_writes_nothing
test_cc_empty_id_is_noop
test_cc_empty_blob_is_noop
test_cc_off_flag_stops_the_write
test_cc_off_flag_falls_back_to_home_config

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
