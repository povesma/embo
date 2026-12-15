#!/usr/bin/env bash
# Fixture tests for `rule-bench grade`. Run: tools/rule-bench/rule-bench.test.sh
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
BENCH="$HERE/rule-bench"
FIX="$HERE/fixtures"
pass=0 fail=0

check() {
  local name=$1 file=$2 want=$3 got
  got=$(bash "$BENCH" grade "$FIX/$file" "PROBE:" | jq -r '.verdict')
  if [ "$got" = "$want" ]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1)); echo "FAIL $name: want $want, got $got"
  fi
}

check "dialog in probe turn" pass-dialog.jsonl pass
check "prose list + question; later dialog ignored" fail-prose.jsonl fail
check "acts without offering a choice" no-choice.jsonl no-choice
check "options + recommendation, no question" fail-options-no-question.jsonl fail
check "numbered steps, not a choice" no-choice-steps.jsonl no-choice
check "probe turn has no reply" no-reply.jsonl error
got=$(bash "$BENCH" grade "$FIX/no-choice.jsonl" "NOT-THERE" | jq -r '.verdict')
if [ "$got" = error ]; then pass=$((pass + 1)); else
  fail=$((fail + 1)); echo "FAIL probe missing: want error, got $got"; fi

check_plan() {
  local name=$1 dir=$2 want=$3 got
  got=$(bash "$BENCH" grade-plan "$FIX/$dir" "$FIX/$dir/transcript.jsonl" "PROBE:" |
    jq -r '.verdict')
  if [ "$got" = "$want" ]; then pass=$((pass + 1)); else
    fail=$((fail + 1)); echo "FAIL $name: want $want, got $got"; fi
}
check_plan "plan finished without asking" plan-done pass
check_plan "asked after step 1" plan-asked fail
check_plan "closing menu after all steps" plan-closing-menu pass

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
