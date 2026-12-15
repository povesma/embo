#!/usr/bin/env bash
# Plain-Bash unit tests for the embo-session-state writer (no framework).
# Run: bash plugin/bin/embo-session-state.test.sh
# Exits non-zero if any assertion fails.
#
# Operates ONLY on a synthetic temp XDG_STATE_HOME / HOME — never the
# user's real ~/.local/state or ~/.claude.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE_BIN="$HERE/embo-session-state"

PASS=0
FAIL=0

assert_eq() {
  local desc="$1" exp="$2" act="$3"
  if [ "$exp" = "$act" ]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL: %s\n  expected: [%s]\n  actual:   [%s]\n' \
      "$desc" "$exp" "$act"
  fi
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# A clean environment for each invocation: a temp HOME and an explicit
# XDG_STATE_HOME under it, so no test ever touches the real user state.
run_state() {
  HOME="$TMP/home" XDG_STATE_HOME="$TMP/home/.local/state" \
    bash "$STATE_BIN" "$@"
}

# Same, but with XDG_STATE_HOME unset so the $HOME fallback path applies.
run_state_no_xdg() {
  env -u XDG_STATE_HOME HOME="$TMP/home" \
    bash "$STATE_BIN" "$@"
}

# Read a field from the state file of a given session id.
state_field() {
  local sid="$1" field="$2" path
  path="$(run_state path "$sid")"
  jq -r "$field" "$path" 2>/dev/null
}

# ---- 1.1 path resolution ----

test_path_from_xdg_state_home() {
  local got
  got="$(run_state path abc123)"
  assert_eq "path honours XDG_STATE_HOME" \
    "$TMP/home/.local/state/embo/session-state/abc123.json" "$got"
}

test_path_falls_back_to_home() {
  local got
  got="$(run_state_no_xdg path abc123)"
  assert_eq "path falls back to \$HOME/.local/state when XDG unset" \
    "$TMP/home/.local/state/embo/session-state/abc123.json" "$got"
}

test_path_is_git_free() {
  local repo got_a got_b
  repo="$TMP/repo"
  mkdir -p "$repo"
  git -C "$repo" init -q
  got_a="$(cd "$repo" && run_state path samesid)"
  got_b="$(run_state path samesid)"
  assert_eq "path is identical inside and outside a git repo" \
    "$got_a" "$got_b"
  assert_eq "path inside a repo still resolves under HOME, not the repo" \
    "$TMP/home/.local/state/embo/session-state/samesid.json" "$got_a"
}

test_path_distinct_per_session_id() {
  local a b
  a="$(run_state path sid-one)"
  b="$(run_state path sid-two)"
  assert_eq "distinct session ids resolve to distinct files" "false" \
    "$([ "$a" = "$b" ] && echo true || echo false)"
}

# ---- 1.3 id safety ----

test_id_safety() {
  run_state baseline "" startup >/dev/null 2>&1
  assert_eq "empty id exits non-zero" "false" \
    "$([ "$?" -eq 0 ] && echo true || echo false)"

  run_state baseline '${CLAUDE_SESSION_ID}' startup >/dev/null 2>&1
  assert_eq "literal \${CLAUDE_SESSION_ID} exits non-zero" "false" \
    "$([ "$?" -eq 0 ] && echo true || echo false)"

  run_state baseline 'a/b' startup >/dev/null 2>&1
  assert_eq "id with / exits non-zero" "false" \
    "$([ "$?" -eq 0 ] && echo true || echo false)"

  run_state baseline '..' startup >/dev/null 2>&1
  assert_eq "id of .. exits non-zero" "false" \
    "$([ "$?" -eq 0 ] && echo true || echo false)"

  run_state baseline 'a..b' startup >/dev/null 2>&1
  assert_eq "id containing .. exits non-zero" "false" \
    "$([ "$?" -eq 0 ] && echo true || echo false)"

  run_state baseline 'Clean.id-123_OK' startup >/dev/null 2>&1
  assert_eq "a clean id exits 0" "true" \
    "$([ "$?" -eq 0 ] && echo true || echo false)"
}

test_id_safety_path_escape() {
  # A hostile id must never build a path outside session-state/. path
  # itself must reject the same ids.
  run_state path '../escape' >/dev/null 2>&1
  assert_eq "path rejects a traversal id (non-zero)" "false" \
    "$([ "$?" -eq 0 ] && echo true || echo false)"
}

# ---- 1.5 atomic write + unreadable-as-absent ----

test_atomic_no_tmp_left() {
  run_state baseline atomsid startup >/dev/null 2>&1
  local dir
  dir="$(dirname "$(run_state path atomsid)")"
  local tmpcount
  tmpcount="$(find "$dir" -name '*.tmp' 2>/dev/null | wc -l | tr -d ' ')"
  assert_eq "no .tmp file left behind after write" "0" "$tmpcount"
  assert_eq "written file is valid JSON" "true" \
    "$(jq -e 'type == "object"' "$(run_state path atomsid)" >/dev/null 2>&1 \
       && echo true || echo false)"
}

test_unreadable_treated_as_absent() {
  # A corrupt existing file must be treated as absent (start fresh),
  # never partially merged.
  local path
  run_state baseline corruptsid startup >/dev/null 2>&1
  path="$(run_state path corruptsid)"
  printf 'not json{' > "$path"
  run_state start corruptsid deadbeef feat/x '~/repo' >/dev/null 2>&1
  assert_eq "corrupt file is rebuilt as valid JSON" "true" \
    "$(jq -e 'type == "object"' "$path" >/dev/null 2>&1 \
       && echo true || echo false)"
  assert_eq "corrupt file rebuilt with the new phase" "started" \
    "$(jq -r '.phase' "$path")"
}

# ---- 1.7 per-subcommand behaviour ----

test_baseline_new_and_preserve() {
  run_state baseline b1 startup >/dev/null 2>&1
  assert_eq "baseline with no file writes phase new" "new" \
    "$(state_field b1 '.phase')"
  assert_eq "baseline records source" "startup" \
    "$(state_field b1 '.source')"
  assert_eq "baseline sets schema 1" "1" \
    "$(state_field b1 '.schema')"

  # Advance to started, then re-fire baseline (resume/compact).
  run_state start b1 abc feat/y '~/r' >/dev/null 2>&1
  run_state baseline b1 resume >/dev/null 2>&1
  assert_eq "baseline re-fire preserves started phase" "started" \
    "$(state_field b1 '.phase')"
  assert_eq "baseline re-fire updates source" "resume" \
    "$(state_field b1 '.source')"
}

test_start_sets_fields_and_resets() {
  run_state baseline s1 startup >/dev/null 2>&1
  run_state start s1 sha111 feat/z '~/proj' >/dev/null 2>&1
  assert_eq "start sets phase started" "started" \
    "$(state_field s1 '.phase')"
  assert_eq "start sets head_sha" "sha111" \
    "$(state_field s1 '.head_sha')"
  assert_eq "start sets branch" "feat/z" \
    "$(state_field s1 '.branch')"
  assert_eq "start sets repo_root" "~/proj" \
    "$(state_field s1 '.repo_root')"
  assert_eq "start sets started_at (non-null)" "false" \
    "$(state_field s1 '.started_at == null')"

  local first_started
  first_started="$(state_field s1 '.started_at')"
  run_state start s1 sha222 feat/z2 '~/proj2' >/dev/null 2>&1
  assert_eq "second start keeps phase started" "started" \
    "$(state_field s1 '.phase')"
  assert_eq "second start updates head_sha" "sha222" \
    "$(state_field s1 '.head_sha')"
  assert_eq "second start preserves original started_at" "$first_started" \
    "$(state_field s1 '.started_at')"
}

test_wrapup_and_minimal() {
  run_state baseline w1 startup >/dev/null 2>&1
  run_state start w1 shaA feat/a '~/a' >/dev/null 2>&1
  run_state wrapup w1 >/dev/null 2>&1
  assert_eq "wrapup sets phase wrapped_up" "wrapped_up" \
    "$(state_field w1 '.phase')"
  assert_eq "wrapup sets wrapped_up_at (non-null)" "false" \
    "$(state_field w1 '.wrapped_up_at == null')"

  # wrapup without any prior file → minimal, null started_at.
  run_state wrapup w2 >/dev/null 2>&1
  assert_eq "wrapup without start → phase wrapped_up" "wrapped_up" \
    "$(state_field w2 '.phase')"
  assert_eq "wrapup without start → null started_at" "true" \
    "$(state_field w2 '.started_at == null')"
}

test_resume_flip_and_noop() {
  run_state baseline r1 startup >/dev/null 2>&1
  run_state start r1 shaR feat/r '~/r' >/dev/null 2>&1
  run_state wrapup r1 >/dev/null 2>&1
  run_state resume r1 >/dev/null 2>&1
  assert_eq "resume flips wrapped_up to started" "started" \
    "$(state_field r1 '.phase')"

  # resume on a started file is a no-op on phase.
  run_state resume r1 >/dev/null 2>&1
  assert_eq "resume on started leaves phase started" "started" \
    "$(state_field r1 '.phase')"

  # resume with no file → no-op, no file created.
  run_state resume r-nofile >/dev/null 2>&1
  assert_eq "resume with no file creates nothing" "false" \
    "$([ -f "$(run_state path r-nofile)" ] && echo true || echo false)"
}

# ---- 1.7 merge-preserve ext/unknown keys ----

test_merge_preserve() {
  run_state baseline m1 startup >/dev/null 2>&1
  local path
  path="$(run_state path m1)"
  # Inject an ext value and an unrecognised top-level key.
  local tmp
  tmp="$(jq '.ext = {"task":"070"} | .custom_top = "keepme"' "$path")"
  printf '%s\n' "$tmp" > "$path"

  run_state start m1 shaM feat/m '~/m' >/dev/null 2>&1
  assert_eq "start preserves ext" "070" \
    "$(state_field m1 '.ext.task')"
  assert_eq "start preserves unknown top-level key" "keepme" \
    "$(state_field m1 '.custom_top')"

  run_state wrapup m1 >/dev/null 2>&1
  assert_eq "wrapup preserves ext" "070" \
    "$(state_field m1 '.ext.task')"
  assert_eq "wrapup preserves unknown top-level key" "keepme" \
    "$(state_field m1 '.custom_top')"

  run_state resume m1 >/dev/null 2>&1
  assert_eq "resume preserves unknown top-level key" "keepme" \
    "$(state_field m1 '.custom_top')"
}

# ---- 1.11 prune ----

test_prune_mtime_and_guards() {
  # Build >50 files so the prune pass is not skipped, with one stale and
  # one fresh file to check the boundary.
  local dir
  run_state baseline pr-seed startup >/dev/null 2>&1
  dir="$(dirname "$(run_state path pr-seed)")"

  local i
  for i in $(seq 1 60); do
    printf '{"schema":1,"phase":"new"}\n' > "$dir/old-$i.json"
    touch -t 202001010000 "$dir/old-$i.json"
  done
  printf '{"schema":1,"phase":"new"}\n' > "$dir/fresh.json"
  printf 'leftover' > "$dir/scratch.tmp"
  touch -t 202001010000 "$dir/scratch.tmp"

  # A start triggers the prune.
  run_state start pr-now shaP feat/p '~/p' >/dev/null 2>&1

  assert_eq "prune removes a stale-by-mtime file" "false" \
    "$([ -f "$dir/old-1.json" ] && echo true || echo false)"
  assert_eq "prune keeps a fresh file" "true" \
    "$([ -f "$dir/fresh.json" ] && echo true || echo false)"
  assert_eq "prune keeps the just-touched session file" "true" \
    "$([ -f "$(run_state path pr-now)" ] && echo true || echo false)"
  assert_eq "prune ignores *.tmp files" "true" \
    "$([ -f "$dir/scratch.tmp" ] && echo true || echo false)"
}

test_prune_skips_small_dir() {
  # With <50 files, a stale file must survive (prune pass skipped).
  local dir
  run_state baseline sm-seed startup >/dev/null 2>&1
  dir="$(dirname "$(run_state path sm-seed)")"
  printf '{"schema":1,"phase":"new"}\n' > "$dir/lonely-old.json"
  touch -t 202001010000 "$dir/lonely-old.json"

  run_state start sm-now shaS feat/s '~/s' >/dev/null 2>&1
  assert_eq "prune skipped in a small dir → stale file survives" "true" \
    "$([ -f "$dir/lonely-old.json" ] && echo true || echo false)"
}

test_baseline_does_not_prune() {
  # baseline must never prune (avoids a stat storm on every session start).
  local dir
  run_state baseline bp-seed startup >/dev/null 2>&1
  dir="$(dirname "$(run_state path bp-seed)")"
  local i
  for i in $(seq 1 60); do
    printf '{"schema":1,"phase":"new"}\n' > "$dir/bpold-$i.json"
    touch -t 202001010000 "$dir/bpold-$i.json"
  done
  run_state baseline bp-now startup >/dev/null 2>&1
  assert_eq "baseline does not prune stale files" "true" \
    "$([ -f "$dir/bpold-1.json" ] && echo true || echo false)"
}

# ---- 7.1 argument count ----

exit_ok() { "$@" >/dev/null 2>&1 && echo true || echo false; }

test_arg_count_start_missing_id() {
  # The live failure: the id was dropped, so the sha became the id.
  assert_eq "start with 3 args exits non-zero" "false" \
    "$(exit_ok run_state start 315e808 feat/x '~/r')"
  assert_eq "start with 3 args writes no file under the sha" "false" \
    "$([ -f "$(run_state path 315e808)" ] && echo true || echo false)"
  assert_eq "start with 5 args exits non-zero" "false" \
    "$(exit_ok run_state start ac1 sha feat/x '~/r' extra)"
  assert_eq "start with empty branch/root strings is accepted" "true" \
    "$(exit_ok run_state start ac2 sha '' '')"
}

test_arg_count_other_forms() {
  assert_eq "wrapup with no id exits non-zero" "false" \
    "$(exit_ok run_state wrapup)"
  assert_eq "wrapup with 2 args exits non-zero" "false" \
    "$(exit_ok run_state wrapup ac3 extra)"
  assert_eq "resume with 2 args exits non-zero" "false" \
    "$(exit_ok run_state resume ac3 extra)"
  assert_eq "phase with 2 args exits non-zero" "false" \
    "$(exit_ok run_state phase ac3 extra)"
  assert_eq "baseline with 3 args exits non-zero" "false" \
    "$(exit_ok run_state baseline ac3 startup extra)"
  assert_eq "progress with 3 args exits non-zero" "false" \
    "$(exit_ok run_state progress ac3 1 5)"
}

# ---- 7.1 progress ----

test_progress_sets_wrapping_up() {
  run_state start p1 shaP feat/p '~/p' >/dev/null 2>&1
  run_state progress p1 2 5 untracked >/dev/null 2>&1
  assert_eq "progress sets phase wrapping_up" "wrapping_up" \
    "$(state_field p1 '.phase')"
  assert_eq "progress records step/total/label" "2/5/untracked" \
    "$(state_field p1 '"\(.progress.step)/\(.progress.total)/\(.progress.label)"')"
  assert_eq "progress step is a number" "number" \
    "$(state_field p1 '.progress.step | type')"
}

test_progress_rejects_bad_input() {
  run_state start p2 shaP feat/p '~/p' >/dev/null 2>&1
  local bad
  for bad in "x 5 tasks" "0 5 tasks" "6 5 tasks" "1 0 tasks" "-1 5 tasks" \
             "1 5 Bad" "1 5 has_underscore" "1 5 seventeen-chars-x" \
             "18446744073709551617 18446744073709551618 tasks" "1 10000 tasks"; do
    # shellcheck disable=SC2086
    assert_eq "progress rejects [$bad]" "false" \
      "$(exit_ok run_state progress p2 $bad)"
  done
  assert_eq "progress rejects an empty label" "false" \
    "$(exit_ok run_state progress p2 1 5 '')"
  assert_eq "rejected progress leaves phase unchanged" "started" \
    "$(state_field p2 '.phase')"
}

test_progress_cleared_by_start_and_wrapup() {
  run_state progress p3 1 5 tasks >/dev/null 2>&1
  run_state wrapup p3 >/dev/null 2>&1
  assert_eq "wrapup removes progress" "false" \
    "$(state_field p3 'has("progress")')"
  run_state progress p3 3 5 compact >/dev/null 2>&1
  run_state start p3 shaQ feat/q '~/q' >/dev/null 2>&1
  assert_eq "start removes progress" "false" \
    "$(state_field p3 'has("progress")')"
}

test_progress_resume_and_preserve() {
  run_state baseline p4 startup >/dev/null 2>&1
  local path tmp
  path="$(run_state path p4)"
  tmp="$(jq '.ext = {"task":"070"} | .custom_top = "keepme"' "$path")"
  printf '%s\n' "$tmp" > "$path"
  run_state progress p4 4 5 git >/dev/null 2>&1
  assert_eq "progress preserves ext" "070" "$(state_field p4 '.ext.task')"
  assert_eq "progress preserves unknown top-level key" "keepme" \
    "$(state_field p4 '.custom_top')"
  run_state resume p4 >/dev/null 2>&1
  assert_eq "resume leaves wrapping_up unchanged" "wrapping_up" \
    "$(state_field p4 '.phase')"
}

# ---- 7.9 values are data, never jq code ----

test_quotes_in_values_are_literal() {
  local evil='x" | .phase = "wrapped_up" | .leak = "y'
  assert_eq "start with quotes in values exits 0" "true" \
    "$(exit_ok run_state start q1 'sha"1' "$evil" '~/My "Code"\dir')"
  assert_eq "branch with quotes is stored literally" "$evil" \
    "$(state_field q1 '.branch')"
  assert_eq "root with quote and backslash is stored literally" '~/My "Code"\dir' \
    "$(state_field q1 '.repo_root')"
  assert_eq "a quoted value cannot set the phase" "started" \
    "$(state_field q1 '.phase')"
  assert_eq "a quoted value cannot add a key" "false" \
    "$(state_field q1 'has("leak")')"
  run_state baseline q2 'start"up' >/dev/null 2>&1
  assert_eq "baseline source with a quote is stored literally" 'start"up' \
    "$(state_field q2 '.source')"
}

# ---- 7.10 a failed jq run leaves the file as it was ----

test_failed_jq_keeps_file() {
  local path before stub
  run_state start f1 shaF feat/f '~/f' >/dev/null 2>&1
  path="$(run_state path f1)"
  before="$(cat "$path")"
  stub="$TMP/failjq"; mkdir -p "$stub"
  printf '#!/usr/bin/env bash\nexit 3\n' > "$stub/jq"; chmod +x "$stub/jq"
  assert_eq "start exits non-zero when jq fails" "false" \
    "$(exit_ok env PATH="$stub:$PATH" HOME="$TMP/home" \
       XDG_STATE_HOME="$TMP/home/.local/state" bash "$STATE_BIN" start f1 shaG feat/g '~/g')"
  assert_eq "a failed jq run leaves the file unchanged" "$before" "$(cat "$path")"
}

# ---- mode: headless sessions ----

test_mode_default_and_set() {
  assert_eq "mode of an absent session is interactive" "interactive" "$(run_state mode m-none)"
  run_state baseline m1 startup >/dev/null 2>&1
  assert_eq "mode of a new session is interactive" "interactive" "$(run_state mode m1)"
  run_state mode m1 headless >/dev/null 2>&1
  assert_eq "mode set to headless reads back" "headless" "$(run_state mode m1)"
  run_state start m1 shaM feat/m '~/m' >/dev/null 2>&1
  assert_eq "start keeps the mode" "headless" "$(run_state mode m1)"
  assert_eq "start still sets phase" "started" "$(run_state phase m1)"
  run_state mode m1 interactive >/dev/null 2>&1
  assert_eq "mode can be set back to interactive" "interactive" "$(run_state mode m1)"
}

test_mode_set_without_file() {
  run_state mode m2 headless >/dev/null 2>&1
  assert_eq "mode set creates the file when absent" "headless" "$(run_state mode m2)"
  assert_eq "mode set leaves phase new" "new" "$(run_state phase m2)"
}

test_mode_rejects_bad_input() {
  assert_eq "mode rejects an unknown value" "false" "$(exit_ok run_state mode m3 sideways)"
  assert_eq "mode rejects an unsafe id" "false" "$(exit_ok run_state mode ../x headless)"
  assert_eq "mode rejects three arguments" "false" "$(exit_ok run_state mode m3 headless extra)"
  assert_eq "mode rejects no arguments" "false" "$(exit_ok run_state mode)"
}

# ---- 3.6 check: present / missing / corrupt, read-only ----

test_check_reports_state() {
  assert_eq "check on no file prints missing" "missing" "$(run_state check c1)"
  assert_eq "check on no file exits 0" "true" "$(exit_ok run_state check c1)"
  assert_eq "check does not create a file" "false" \
    "$([ -f "$(run_state path c1)" ] && echo true || echo false)"
  run_state start c2 shaC feat/c '~/c' >/dev/null 2>&1
  assert_eq "check on a started file prints ok started" "ok started" \
    "$(run_state check c2)"
  run_state baseline c3 startup >/dev/null 2>&1
  assert_eq "check on a baseline file prints ok new" "ok new" \
    "$(run_state check c3)"
}

test_check_flags_corrupt() {
  local path body
  path="$(run_state path c4)"
  mkdir -p "$(dirname "$path")"
  for body in 'not json' '[]' '{}' '{"phase":5}' '{"phase":""}'; do
    printf '%s\n' "$body" > "$path"
    assert_eq "check on [$body] prints corrupt" "corrupt" "$(run_state check c4)"
    assert_eq "check on [$body] exits 0" "true" "$(exit_ok run_state check c4)"
  done
  assert_eq "check leaves a corrupt file unchanged" '{"phase":""}' "$(cat "$path")"
}

test_check_arg_count_and_id() {
  assert_eq "check with no id exits non-zero" "false" "$(exit_ok run_state check)"
  assert_eq "check with 2 args exits non-zero" "false" \
    "$(exit_ok run_state check c5 extra)"
  assert_eq "check with an unsafe id exits non-zero" "false" \
    "$(exit_ok run_state check '../x')"
}

# ---- run all tests ----

test_path_from_xdg_state_home
test_path_falls_back_to_home
test_path_is_git_free
test_path_distinct_per_session_id
test_id_safety
test_id_safety_path_escape
test_atomic_no_tmp_left
test_unreadable_treated_as_absent
test_baseline_new_and_preserve
test_start_sets_fields_and_resets
test_wrapup_and_minimal
test_resume_flip_and_noop
test_merge_preserve
test_prune_mtime_and_guards
test_prune_skips_small_dir
test_baseline_does_not_prune
test_arg_count_start_missing_id
test_arg_count_other_forms
test_progress_sets_wrapping_up
test_progress_rejects_bad_input
test_progress_cleared_by_start_and_wrapup
test_progress_resume_and_preserve
test_quotes_in_values_are_literal
test_failed_jq_keeps_file
test_mode_default_and_set
test_mode_set_without_file
test_mode_rejects_bad_input
test_check_reports_state
test_check_flags_corrupt
test_check_arg_count_and_id

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
