#!/usr/bin/env bash
# Plain-Bash tests for the embo-task-state wrapper.
# Run: bash plugin/bin/embo-task-state.test.sh
# Exits non-zero if any assertion fails.
#
# Verifies the wrapper's set/get/clear lifecycle, id-safety rejection,
# and absent/unreadable-state fallback, operating on a synthetic temp
# dir via EMBO_TASK_STATE_DIR — never the real project tmp/.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WRAPPER="$HERE/embo-task-state"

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
assert_status() {
  local desc="$1" exp="$2" act="$3"
  if [ "$exp" -eq "$act" ]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL: %s\n  expected exit: [%s]\n  actual exit:   [%s]\n' \
      "$desc" "$exp" "$act"
  fi
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

export EMBO_TASK_STATE_DIR="$TMP/embo-task-state"

# get on an absent session: empty output, exit 0.
out="$("$WRAPPER" get missing-session 2>/dev/null)"
status=$?
assert_eq "get on absent session prints nothing" "" "$out"
assert_status "get on absent session exits 0" 0 "$status"

# set then get round-trips the task number.
"$WRAPPER" set sess1 055 >/dev/null 2>&1
out="$("$WRAPPER" get sess1 2>/dev/null)"
assert_eq "get returns the task number just set" "055" "$out"

# set overwrites a prior value for the same session.
"$WRAPPER" set sess1 068 >/dev/null 2>&1
out="$("$WRAPPER" get sess1 2>/dev/null)"
assert_eq "set overwrites the prior value" "068" "$out"

# a second session's state is independent.
"$WRAPPER" set sess2 012 >/dev/null 2>&1
out1="$("$WRAPPER" get sess1 2>/dev/null)"
out2="$("$WRAPPER" get sess2 2>/dev/null)"
assert_eq "sess1 state unaffected by sess2 write" "068" "$out1"
assert_eq "sess2 state recorded independently" "012" "$out2"

# clear removes the state file; get then returns empty.
"$WRAPPER" clear sess1 >/dev/null 2>&1
out="$("$WRAPPER" get sess1 2>/dev/null)"
assert_eq "get after clear prints nothing" "" "$out"
[ -f "$EMBO_TASK_STATE_DIR/sess1.json" ]
assert_status "clear removes the state file" 1 "$?"

# clear on an absent session is a no-op (idempotent, exit 0).
"$WRAPPER" clear never-existed >/dev/null 2>&1
status=$?
assert_status "clear on absent session exits 0" 0 "$status"

# invalid ids are rejected on set and get.
"$WRAPPER" set "../escape" 055 >/dev/null 2>&1
status=$?
assert_status "set rejects an id containing .." 2 "$status"

"$WRAPPER" get "bad id" >/dev/null 2>&1
status=$?
assert_status "get rejects an id with a space" 2 "$status"

"$WRAPPER" set "" 055 >/dev/null 2>&1
status=$?
assert_status "set rejects an empty id" 2 "$status"

# set with no task_number argument is a usage error.
"$WRAPPER" set sess3 >/dev/null 2>&1
status=$?
assert_status "set with no task_number exits non-zero" 2 "$status"

# unknown subcommand is a usage error.
"$WRAPPER" bogus >/dev/null 2>&1
status=$?
assert_status "unknown subcommand exits non-zero" 2 "$status"

# ---- open: task lists with open items, no session id ----
R="$TMP/repo"
mkdir -p "$R/tasks/001-A" "$R/tasks/002-B" "$R/tasks/003-C"
printf -- '- [ ] one\n- [~] two\n  - [ ] three\n- [X] done\n' > "$R/tasks/001-A/x-tasks.md"
printf -- '- [X] all done\n' > "$R/tasks/002-B/y-tasks.md"
printf -- '- [~] busy\n' > "$R/tasks/003-C/z-tasks.md"
printf -- '- [ ] not a task list\n' > "$R/tasks/003-C/z-prd.md"
touch -t 202601010000 "$R/tasks/001-A/x-tasks.md"
touch -t 202602010000 "$R/tasks/003-C/z-tasks.md"

out="$("$WRAPPER" open "$R" 2>/dev/null)"
assert_status "open exits 0" 0 "$?"
assert_eq "open lists task lists with open items, newest first" \
  "$(printf 'tasks/003-C/z-tasks.md [ ]=0 [~]=1\ntasks/001-A/x-tasks.md [ ]=2 [~]=1')" "$out"

empty="$TMP/empty"; mkdir -p "$empty"
out="$("$WRAPPER" open "$empty" 2>/dev/null)"
assert_eq "open on a folder without tasks/ prints 'no open task lists'" "no open task lists" "$out"

for i in 01 02 03 04 05 06 07 08 09 10 11 12; do
  mkdir -p "$R/tasks/1$i-M"; printf -- '- [ ] x\n' > "$R/tasks/1$i-M/m-tasks.md"
done
out="$("$WRAPPER" open "$R" 2>/dev/null)"
assert_eq "open prints at most 10 lines" "10" "$(printf '%s\n' "$out" | grep -c .)"

"$WRAPPER" open "$R" extra >/dev/null 2>&1
assert_status "open with two arguments exits non-zero" 2 "$?"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
