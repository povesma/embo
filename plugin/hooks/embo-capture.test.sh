#!/usr/bin/env bash
# Plain-bash unit tests for embo-capture.sh (no framework).
# Run: bash .claude/hooks/embo-capture.test.sh
# Exits non-zero if any assertion fails.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WRAP="$HERE/embo-capture.sh"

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

assert_contains() {
  local desc="$1" needle="$2" hay="$3"
  case "$hay" in
    *"$needle"*) PASS=$((PASS + 1)) ;;
    *)
      FAIL=$((FAIL + 1))
      printf 'FAIL: %s\n  missing: [%s]\n  in:      [%s]\n' \
        "$desc" "$needle" "$hay"
      ;;
  esac
}

assert_not_contains() {
  local desc="$1" needle="$2" hay="$3"
  case "$hay" in
    *"$needle"*)
      FAIL=$((FAIL + 1))
      printf 'FAIL: %s\n  unexpected: [%s]\n  in: [%s]\n' \
        "$desc" "$needle" "$hay"
      ;;
    *) PASS=$((PASS + 1)) ;;
  esac
}

# b64 <string> -> base64 of the string (the hook's encoding step)
b64() { printf '%s' "$1" | base64 | tr -d '\n'; }

# run the wrapper in an isolated scratch dir; echo stdout; write the
# wrapper's exit code to RC_FILE so it survives $(...) subshell capture.
SCRATCH="$(mktemp -d)"
RC_FILE="$(mktemp)"
run() {
  # run <command-string> ; prints wrapper stdout; RC via rc() after.
  local enc; enc="$(b64 "$1")"
  ( cd "$SCRATCH" && bash "$WRAP" --b64 "$enc" )
  printf '%s' "$?" > "$RC_FILE"
}
rc() { cat "$RC_FILE"; }

# ---- 1.1 exit-code pass-through ----
run 'true' >/dev/null;  assert_eq "exit 0 propagates" "0" "$(rc)"
run 'exit 7' >/dev/null; assert_eq "exit 7 propagates" "7" "$(rc)"
run 'sh -c "exit 3"' >/dev/null; assert_eq "exit 3 via child" "3" "$(rc)"

# ---- 1.3 / 1.4 inline threshold (<=10 lines AND <=300 bytes) ----
OUT="$(run 'printf "hello\n"')"
assert_eq        "small: exit ok"        "0" "$(rc)"
assert_contains  "small: prints output"  "hello" "$OUT"
assert_not_contains "small: no marker"   "[embo-capture]" "$OUT"

# 11 lines -> exceeds line cap -> marker
OUT="$(run 'for i in $(seq 1 11); do echo line$i; done')"
assert_contains  "11 lines: marker present" "[embo-capture]" "$OUT"

# >300 bytes on a single line -> exceeds byte cap -> marker
OUT="$(run 'printf "%0.sX" $(seq 1 400); echo')"
assert_contains  ">300 bytes: marker present" "[embo-capture]" "$OUT"

# exactly at the edge: 10 lines, small bytes -> inline
OUT="$(run 'for i in $(seq 1 10); do echo s; done')"
assert_not_contains "10 lines inline (no marker)" "[embo-capture]" "$OUT"

# ---- 1.5 / 1.6 marker contract ----
OUT="$(run 'for i in $(seq 1 50); do echo row$i; done')"
assert_contains "marker: prefix"        "[embo-capture] truncated" "$OUT"
assert_contains "marker: lines word"    "lines" "$OUT"
assert_contains "marker: bytes word"    "bytes" "$OUT"
assert_contains "marker: full output"   "Full output:" "$OUT"
assert_contains "marker: exit shown"    "(exit=0)" "$OUT"
assert_contains "marker: preview line"  "row1" "$OUT"
# preview is only the first lines, not the whole output
assert_not_contains "marker: not full inline" "row50" "$OUT"

# marker carries the wrapped command's real exit code
OUT="$(run 'for i in $(seq 1 50); do echo row$i; done; exit 4')"
assert_eq       "marker: rc propagates"  "4" "$(rc)"
assert_contains "marker: exit=4"         "(exit=4)" "$OUT"

# ---- 1.7 / 1.8 per-call file holds FULL output ----
OUT="$(run 'for i in $(seq 1 50); do echo row$i; done')"
# extract the path token from the marker (the indented line after it)
FILE="$(printf '%s' "$OUT" | sed -nE 's/^[[:space:]]*([^[:space:]]+\.log)[[:space:]]*\(exit=.*/\1/p' | head -1)"
assert_contains "file: path under tmp/cap" "tmp/cap/" "$FILE"
if [ -n "$FILE" ] && [ -f "$SCRATCH/$FILE" ]; then
  FULL="$(cat "$SCRATCH/$FILE")"
  assert_contains "file: has first line"  "row1"  "$FULL"
  assert_contains "file: has last line"   "row50" "$FULL"
else
  FAIL=$((FAIL + 1)); printf 'FAIL: file: captured log not found [%s]\n' "$FILE"
fi

# two calls -> two distinct files (unique per call)
F1="$(run 'seq 1 50' | sed -nE 's/^[[:space:]]*([^[:space:]]+\.log)[[:space:]]*\(exit=.*/\1/p' | head -1)"
F2="$(run 'seq 1 50' | sed -nE 's/^[[:space:]]*([^[:space:]]+\.log)[[:space:]]*\(exit=.*/\1/p' | head -1)"
if [ "$F1" != "$F2" ]; then PASS=$((PASS + 1)); else
  FAIL=$((FAIL + 1)); printf 'FAIL: per-call files not unique [%s == %s]\n' "$F1" "$F2"
fi

# ---- 029/3.1 compound exit-code semantics (wrapper UNCHANGED) ----
# Wrapped execution must equal unwrapped bash: && / || short-circuit,
# ; and | report the last segment, no pipefail injection.

OUT="$(run 'false && echo x')"
assert_eq "&&: short-circuit rc"        "1" "$(rc)"
assert_not_contains "&&: rhs not run"   "x" "$OUT"
run 'true && sh -c "exit 5"' >/dev/null
assert_eq "&&: rhs rc propagates"       "5" "$(rc)"
run 'false || true' >/dev/null
assert_eq "||: recovers to 0"           "0" "$(rc)"
OUT="$(run 'echo a; false; echo b')"
assert_eq ";: last segment rc"          "0" "$(rc)"
assert_contains ";: all segments ran"   "b" "$OUT"
run 'false | true' >/dev/null
assert_eq "|: no pipefail (rc 0)"       "0" "$(rc)"
run 'true | sh -c "exit 9"' >/dev/null
assert_eq "|: last segment rc"          "9" "$(rc)"

# compound + large output: marker carries the compound's real code
OUT="$(run 'seq 1 50 && sh -c "exit 6"')"
assert_eq       "compound marker: rc"      "6" "$(rc)"
assert_contains "compound marker: exit=6"  "(exit=6)" "$OUT"
assert_contains "compound marker: present" "[embo-capture]" "$OUT"

# ---- 030/2.1 --filter-b64 mode: happy path ----
# runf <filter-chain> <upstream> ; stderr captured to ERR_FILE.
ERR_FILE="$(mktemp)"
runf() {
  local encf encu; encf="$(b64 "$1")"; encu="$(b64 "$2")"
  ( cd "$SCRATCH" && bash "$WRAP" --filter-b64 "$encf" --b64 "$encu" ) \
    2>"$ERR_FILE"
  printf '%s' "$?" > "$RC_FILE"
}
# path extraction for the filter-mode marker line
fpath() {
  printf '%s' "$1" | sed -nE \
    's/^[[:space:]]*([^[:space:]]+\.log)[[:space:]]*\(.*upstream exit=.*/\1/p' \
    | head -1
}

OUT="$(runf 'head -3' 'for i in $(seq 1 50); do echo row$i; done')"
assert_eq           "fm: rc is filter exit (0)"   "0" "$(rc)"
assert_contains     "fm: view first line"         "row1" "$OUT"
assert_contains     "fm: view third line"         "row3" "$OUT"
assert_not_contains "fm: view stops at filter"    "row4" "$OUT"
assert_contains     "fm: marker prefix"   "[embo-capture] filtered view" "$OUT"
assert_contains     "fm: marker upstream exit"    "upstream exit=0" "$OUT"
assert_contains     "fm: marker filter exit"      "filter exit=0" "$OUT"
assert_contains     "fm: marker lines word"       "lines" "$OUT"
assert_contains     "fm: marker bytes word"       "bytes" "$OUT"

FILE="$(fpath "$OUT")"
assert_contains "fm: path under tmp/cap" "tmp/cap/" "$FILE"
if [ -n "$FILE" ] && [ -f "$SCRATCH/$FILE" ]; then
  FULL="$(cat "$SCRATCH/$FILE")"
  assert_contains "fm: file has first line"     "row1"  "$FULL"
  assert_contains "fm: file has UNFILTERED tail" "row50" "$FULL"
else
  FAIL=$((FAIL + 1)); printf 'FAIL: fm: capture file not found [%s]\n' "$FILE"
fi

# multi-segment filter chain
OUT="$(runf 'grep row | head -2' 'for i in $(seq 1 9); do echo row$i; done')"
assert_eq           "fm chain: rc 0"        "0" "$(rc)"
assert_contains     "fm chain: row2 shown"  "row2" "$OUT"
assert_not_contains "fm chain: row3 cut"    "row3" "$OUT"

# ---- 030/2.2 --filter-b64 mode: edge semantics ----

# failing upstream: marker reveals it; wrapper still exits with filter's 0
OUT="$(runf 'head -3' 'for i in $(seq 1 50); do echo row$i; done; exit 4')"
assert_eq       "fm: rc stays filter (0)"     "0" "$(rc)"
assert_contains "fm: marker upstream exit=4"  "upstream exit=4" "$OUT"

# grep no-match: filter exit propagates as wrapper exit
OUT="$(runf 'grep zzz' 'echo row1')"
assert_eq       "fm: grep no-match rc 1"      "1" "$(rc)"
assert_contains "fm: marker filter exit=1"    "filter exit=1" "$OUT"

# stderr stays out of the filter path and is emitted separately
OUT="$(runf 'cat' 'echo data; echo oops >&2')"
assert_contains     "fm: stdout passes filter"  "data" "$OUT"
assert_not_contains "fm: stderr not in view"    "oops" "$OUT"
assert_contains     "fm: stderr emitted"        "oops" "$(cat "$ERR_FILE")"
FILE="$(fpath "$OUT")"
if [ -n "$FILE" ] && [ -f "$SCRATCH/$FILE" ]; then
  assert_not_contains "fm: capture file stdout-only" "oops" \
    "$(cat "$SCRATCH/$FILE")"
else
  FAIL=$((FAIL + 1)); printf 'FAIL: fm: stderr-test file not found\n'
fi

# large filtered view: preview thresholds still apply
OUT="$(runf 'cat' 'for i in $(seq 1 50); do echo row$i; done')"
assert_contains     "fm large view: preview row1"  "row1" "$OUT"
assert_not_contains "fm large view: row50 cut"     "row50" "$OUT"
assert_contains     "fm large view: marker"  "[embo-capture] filtered view" "$OUT"

# usage guard: --filter-b64 without --b64 payload
( cd "$SCRATCH" && bash "$WRAP" --filter-b64 "$(b64 'head -1')" ) \
  >/dev/null 2>&1
assert_eq "fm: missing --b64 usage exit" "64" "$?"

# ---- the folder cannot be written: the command still runs, uncaptured ----
run_blocked() { # <wrapper args...>
  ( cd "$SCRATCH" && EMBO_CAPTURE_DIR=blocked/cap bash "$WRAP" "$@" ) 2>/dev/null
  printf '%s' "$?" > "$RC_FILE"
}

test_unwritable_folder_still_runs_the_command() {
  local out
  out="$(run_blocked --b64 "$(b64 'seq 1 50; exit 7')")"
  assert_eq "unwritable: exit code kept" "7" "$(rc)"
  assert_eq "unwritable: whole output printed" "$(seq 1 50)" "$out"
}

test_unwritable_folder_still_runs_the_filter() {
  local out
  out="$(run_blocked --filter-b64 "$(b64 'grep 7')" --b64 "$(b64 'seq 1 10; exit 4')")"
  assert_eq "unwritable filter: filter exit code" "0" "$(rc)"
  assert_eq "unwritable filter: filtered output" "7" "$out"
}

: > "$SCRATCH/blocked"
test_unwritable_folder_still_runs_the_command
test_unwritable_folder_still_runs_the_filter

rm -rf "$SCRATCH" "$RC_FILE" "$ERR_FILE"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
