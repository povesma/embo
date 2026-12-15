#!/usr/bin/env bash
# Plain-Bash tests for the embo-next wrapper.
# Run: bash plugin/bin/embo-next.test.sh
# Exits non-zero if any assertion fails. Each case builds its own
# temporary git repo with a tasks/ tree; the real repo is never read.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WRAPPER="$HERE/embo-next"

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

new_repo() {
  local dir="$TMP/$1"
  mkdir -p "$dir/tasks"
  git -C "$dir" init -q
  git -C "$dir" config user.email test@example.com
  git -C "$dir" config user.name test
  printf '%s' "$dir"
}

write_tasks() {
  local repo="$1" folder="$2" body="$3"
  mkdir -p "$repo/tasks/$folder"
  printf '%s\n' "$body" \
    >"$repo/tasks/$folder/2026-01-01-${folder##*/}-tasks.md"
}

tasks_json() {
  (cd "$1" && "$WRAPPER" tasks)
}

test_lists_only_open_task_lists() {
  local repo
  repo="$(new_repo open-only)"
  write_tasks "$repo" "010-OPEN" "# open
## Tasks
- [ ] 1.0 story"
  write_tasks "$repo" "011-STARTED" "# started
## Tasks
- [~] 1.0 story"
  write_tasks "$repo" "012-DONE" "# done
## Tasks
- [X] 1.0 story"
  write_tasks "$repo" "archive/013-OLD" "# archived
## Tasks
- [ ] 1.0 story"
  assert_eq "only open, non-archived task lists are listed" \
    '["010","011"]' "$(tasks_json "$repo" | jq -c '[.[].task] | sort')"
}

test_reads_header_fields() {
  local repo
  repo="$(new_repo fields)"
  write_tasks "$repo" "020-FIELDS" "# fields
**Priority**: high
**Why**: unblocks the release
**Blocks**: 021, 022
## Tasks
- [ ] 1.0 story"
  local json
  json="$(tasks_json "$repo" | jq -c '.[0]')"
  assert_eq "priority is read" "high" "$(jq -r '.priority' <<<"$json")"
  assert_eq "why is read" "unblocks the release" \
    "$(jq -r '.why' <<<"$json")"
  assert_eq "blocks is read as a list" '["021","022"]' \
    "$(jq -c '.blocks' <<<"$json")"
}

test_missing_fields_are_not_declared() {
  local repo
  repo="$(new_repo bare)"
  write_tasks "$repo" "030-BARE" "# bare
## Tasks
- [ ] 1.0 story"
  local json
  json="$(tasks_json "$repo" | jq -c '.[0]')"
  assert_eq "missing priority is null" "null" "$(jq -r '.priority' <<<"$json")"
  assert_eq "missing why is null" "null" "$(jq -r '.why' <<<"$json")"
  assert_eq "missing blocks is empty" "[]" "$(jq -c '.blocks' <<<"$json")"
}

test_fields_below_tasks_heading_are_ignored() {
  local repo
  repo="$(new_repo body-field)"
  write_tasks "$repo" "040-BODY" "# body
## Tasks
- [ ] 1.0 story
**Priority**: high"
  assert_eq "a priority line inside the task body is not a header field" \
    "null" "$(tasks_json "$repo" | jq -r '.[0].priority')"
}

test_started_flag() {
  local repo
  repo="$(new_repo started)"
  write_tasks "$repo" "050-NEW" "# new
## Tasks
- [ ] 1.0 story"
  write_tasks "$repo" "051-WIP" "# wip
## Tasks
- [~] 1.1 coded
- [ ] 1.2 next"
  assert_eq "started is true only for lists with a [~] item" \
    '[{"task":"050","started":false},{"task":"051","started":true}]' \
    "$(tasks_json "$repo" | jq -c '[.[] | {task, started}] | sort_by(.task)')"
}

test_no_tasks_dir_gives_empty_list() {
  local repo="$TMP/no-tasks"
  mkdir -p "$repo"
  git -C "$repo" init -q
  assert_eq "a repo without tasks/ gives an empty list" "[]" \
    "$(tasks_json "$repo" | jq -c '.')"
}

commit_all() {
  local repo="$1" date="$2"
  git -C "$repo" add -A
  GIT_AUTHOR_DATE="$date" GIT_COMMITTER_DATE="$date" \
    git -C "$repo" commit -q -m "fixture $date"
}

rank_order() {
  (cd "$1" && shift && "$WRAPPER" rank "$@") \
    | grep -v '^note:' | cut -d'|' -f1 | tr -d ' ' | paste -sd, -
}

rank_rules() {
  (cd "$1" && shift && "$WRAPPER" rank "$@") \
    | grep -v '^note:' | awk -F' [|] ' '{print $1 ":" $3}' | paste -sd, -
}

test_inferred_blocks_then_started_then_recent() {
  local repo
  repo="$(new_repo inferred)"
  write_tasks "$repo" "060-BLOCKER" "# blocker
**Blocks**: 061
## Tasks
- [ ] 1.0 story"
  write_tasks "$repo" "061-WIP" "# wip
## Tasks
- [~] 1.0 story"
  commit_all "$repo" "2026-01-01T10:00:00"
  write_tasks "$repo" "062-NEWEST" "# newest
## Tasks
- [ ] 1.0 story"
  commit_all "$repo" "2026-01-05T10:00:00"
  assert_eq "blocks beats started beats recent" \
    "060:blocks,061:started,062:recent" "$(rank_rules "$repo")"
}

test_blocks_counts_only_open_tasks() {
  local repo
  repo="$(new_repo blocks-closed)"
  write_tasks "$repo" "070-BLOCKS-DONE" "# blocks a finished task
**Blocks**: 071
## Tasks
- [ ] 1.0 story"
  write_tasks "$repo" "071-DONE" "# done
## Tasks
- [X] 1.0 story"
  commit_all "$repo" "2026-01-01T10:00:00"
  assert_eq "blocking a finished task is not the blocks rule" \
    "070:recent" "$(rank_rules "$repo")"
}

test_recent_uses_commit_date_and_uncommitted_is_newest() {
  local repo
  repo="$(new_repo recency)"
  write_tasks "$repo" "080-OLD" "# old
## Tasks
- [ ] 1.0 story"
  commit_all "$repo" "2026-01-01T10:00:00"
  write_tasks "$repo" "081-NEW" "# new
## Tasks
- [ ] 1.0 story"
  commit_all "$repo" "2026-01-03T10:00:00"
  write_tasks "$repo" "079-DIRTY" "# uncommitted
## Tasks
- [ ] 1.0 story"
  assert_eq "uncommitted first, then newer commit, then older" \
    "079,081,080" "$(rank_order "$repo")"
}

test_ties_break_by_task_number() {
  local repo
  repo="$(new_repo ties)"
  write_tasks "$repo" "091-B" "# b
## Tasks
- [ ] 1.0 story"
  write_tasks "$repo" "090-A" "# a
## Tasks
- [ ] 1.0 story"
  commit_all "$repo" "2026-01-01T10:00:00"
  assert_eq "same commit date: lower task number first" \
    "090,091" "$(rank_order "$repo")"
}

test_active_task_counts_as_started() {
  local repo
  repo="$(new_repo active)"
  write_tasks "$repo" "100-OTHER" "# other
## Tasks
- [ ] 1.0 story"
  write_tasks "$repo" "101-ACTIVE" "# active
## Tasks
- [ ] 1.0 story"
  commit_all "$repo" "2026-01-01T10:00:00"
  EMBO_TASK_STATE_DIR="$repo/tmp/embo-task-state" \
    "$HERE/embo-task-state" set sessA 101 >/dev/null 2>&1
  assert_eq "the session's active task ranks as started" \
    "101:started,100:recent" \
    "$(EMBO_TASK_STATE_DIR="$repo/tmp/embo-task-state" \
       rank_rules "$repo" --session sessA)"
}

test_line_format() {
  local repo
  repo="$(new_repo format)"
  write_tasks "$repo" "110-ONE" "# one
**Blocks**: 111
## Tasks
- [ ] 1.0 story"
  write_tasks "$repo" "111-TWO" "# two
## Tasks
- [ ] 1.0 story"
  commit_all "$repo" "2026-01-01T10:00:00"
  assert_eq "line is task | source | rule | reason" \
    "110 | inferred | blocks | blocks 111" \
    "$( (cd "$repo" && "$WRAPPER" rank) | head -1)"
}

test_order_is_stable_across_clone() {
  local repo clone
  repo="$(new_repo stable)"
  write_tasks "$repo" "120-A" "# a
## Tasks
- [ ] 1.0 story"
  commit_all "$repo" "2026-01-02T10:00:00"
  write_tasks "$repo" "121-B" "# b
## Tasks
- [ ] 1.0 story"
  commit_all "$repo" "2026-01-01T10:00:00"
  clone="$TMP/stable-clone"
  git clone -q "$repo" "$clone"
  touch "$clone/tasks/121-B/2026-01-01-121-B-tasks.md"
  assert_eq "a fresh clone with touched files ranks the same" \
    "$(rank_order "$repo")" "$(rank_order "$clone")"
  assert_eq "two runs give the same order" \
    "$(rank_order "$repo")" "$(rank_order "$repo")"
}

rank_notes() {
  (cd "$1" && shift && "$WRAPPER" rank "$@") | grep '^note:' | paste -sd'|' -
}

test_priority_beats_inferred() {
  local repo
  repo="$(new_repo priority)"
  write_tasks "$repo" "130-BLOCKER" "# blocker
**Blocks**: 131
## Tasks
- [ ] 1.0 story"
  write_tasks "$repo" "131-BLOCKED" "# blocked
## Tasks
- [ ] 1.0 story"
  write_tasks "$repo" "132-LOW" "# low
**Priority**: low
## Tasks
- [ ] 1.0 story"
  write_tasks "$repo" "133-HIGH" "# high
**Priority**: high
**Why**: ship first
## Tasks
- [ ] 1.0 story"
  commit_all "$repo" "2026-01-01T10:00:00"
  assert_eq "high > low > inferred blocks > recent" \
    "133:priority high,132:priority low,130:blocks,131:recent" \
    "$(rank_rules "$repo")"
  assert_eq "declared priority line uses the Why text" \
    "133 | task doc | priority high | ship first" \
    "$( (cd "$repo" && "$WRAPPER" rank) | head -1)"
  assert_eq "priority without Why has a default reason" \
    "132 | task doc | priority low | priority low declared" \
    "$( (cd "$repo" && "$WRAPPER" rank) | sed -n 2p)"
}

test_same_priority_uses_inferred_order() {
  local repo
  repo="$(new_repo same-priority)"
  write_tasks "$repo" "140-PLAIN" "# plain
**Priority**: medium
## Tasks
- [ ] 1.0 story"
  write_tasks "$repo" "141-WIP" "# wip
**Priority**: medium
## Tasks
- [~] 1.0 story"
  commit_all "$repo" "2026-01-01T10:00:00"
  assert_eq "equal priority: started before plain" \
    "141,140" "$(rank_order "$repo")"
}

test_unknown_priority_is_ignored_with_note() {
  local repo
  repo="$(new_repo odd-priority)"
  write_tasks "$repo" "150-ODD" "# odd
**Priority**: urgent-ish
## Tasks
- [ ] 1.0 story"
  commit_all "$repo" "2026-01-01T10:00:00"
  assert_eq "an unknown priority value falls back to inferred" \
    "150:recent" "$(rank_rules "$repo")"
  assert_eq "an unknown priority value is noted" \
    "note: 150 priority 'urgent-ish' is not high, medium or low; ignored" \
    "$(rank_notes "$repo")"
}

test_request_ranks_named_tasks_first() {
  local repo
  repo="$(new_repo request)"
  write_tasks "$repo" "007-SMALL" "# small number
## Tasks
- [ ] 1.0 story"
  write_tasks "$repo" "160-DECLARED" "# declared
**Priority**: high
## Tasks
- [ ] 1.0 story"
  write_tasks "$repo" "161-ASKED" "# asked
## Tasks
- [ ] 1.0 story"
  commit_all "$repo" "2026-01-01T10:00:00"
  assert_eq "requested tasks first, in argument order; 7 matches 007" \
    "161:request,007:request,160:priority high" \
    "$(rank_rules "$repo" 161 7)"
  assert_eq "request line format" \
    "161 | request | request | named in this session" \
    "$( (cd "$repo" && "$WRAPPER" rank 161) | head -1)"
  assert_eq "a request above a declared priority is noted" \
    "note: request ranks above declared priority of 160" \
    "$(rank_notes "$repo" 161)"
}

test_request_matching_no_task_is_noted() {
  local repo
  repo="$(new_repo request-miss)"
  write_tasks "$repo" "170-ONLY" "# only
## Tasks
- [ ] 1.0 story"
  commit_all "$repo" "2026-01-01T10:00:00"
  assert_eq "an unmatched request leaves the order alone" \
    "170:recent" "$(rank_rules "$repo" 999)"
  assert_eq "an unmatched request is noted" \
    "note: request 999 matches no open task" "$(rank_notes "$repo" 999)"
}

coord_repo() {
  local repo
  repo="$(new_repo "$1")"
  write_tasks "$repo" "180-B" "# b
## Tasks
- [ ] 1.0 story"
  write_tasks "$repo" "181-A" "# a
## Tasks
- [ ] 1.0 story"
  write_tasks "$repo" "182-DECLARED" "# declared
**Priority**: high
## Tasks
- [ ] 1.0 story"
  printf '# project\n\nembo-coordinator-priorities: coord/priorities.json\n' \
    >"$repo/CLAUDE.md"
  mkdir -p "$repo/coord"
  printf '%s' "$repo"
}

test_coordinator_ranks_first_in_its_order() {
  local repo
  repo="$(coord_repo coord)"
  printf '[{"task":"181","reason":"release blocker"},{"task":"180"}]' \
    >"$repo/coord/priorities.json"
  commit_all "$repo" "2026-01-01T10:00:00"
  assert_eq "coordinator list first in its order, then lower sources" \
    "181:coordinator,180:coordinator,182:priority high" \
    "$(rank_rules "$repo")"
  assert_eq "coordinator line carries its reason" \
    "181 | coordinator | coordinator | release blocker" \
    "$( (cd "$repo" && "$WRAPPER" rank) | head -1)"
  assert_eq "a coordinator entry without reason gets a default" \
    "180 | coordinator | coordinator | listed by the coordinator" \
    "$( (cd "$repo" && "$WRAPPER" rank) | sed -n 2p)"
  assert_eq "no notes when the coordinator list is clean" \
    "" "$(rank_notes "$repo")"
}

test_coordinator_overrides_request_with_note() {
  local repo
  repo="$(coord_repo coord-request)"
  printf '[{"task":"181","reason":"first"}]' >"$repo/coord/priorities.json"
  commit_all "$repo" "2026-01-01T10:00:00"
  assert_eq "coordinator above request" \
    "181:coordinator,182:request,180:recent" \
    "$(rank_rules "$repo" 182)"
  assert_eq "the overridden request is noted" \
    "note: coordinator priorities rank above request 182" \
    "$(rank_notes "$repo" 182)"
}

test_coordinator_bad_input_is_noted_and_skipped() {
  local repo
  repo="$(coord_repo coord-missing)"
  commit_all "$repo" "2026-01-01T10:00:00"
  assert_eq "missing coordinator file is noted" \
    "note: coordinator priorities file coord/priorities.json not found; skipped" \
    "$(rank_notes "$repo")"
  assert_eq "missing coordinator file: ranking continues" \
    "182,180,181" "$(rank_order "$repo")"

  repo="$(coord_repo coord-malformed)"
  printf '{"not": "a list"' >"$repo/coord/priorities.json"
  commit_all "$repo" "2026-01-01T10:00:00"
  assert_eq "malformed coordinator file is noted" \
    "note: coordinator priorities file coord/priorities.json is not a valid list; skipped" \
    "$(rank_notes "$repo")"

  repo="$(coord_repo coord-empty)"
  printf '[]' >"$repo/coord/priorities.json"
  commit_all "$repo" "2026-01-01T10:00:00"
  assert_eq "empty coordinator list is noted" \
    "note: coordinator declared, no priorities supplied" \
    "$(rank_notes "$repo")"

  repo="$(coord_repo coord-unknown)"
  printf '[{"task":"999"},{"task":"180"}]' >"$repo/coord/priorities.json"
  commit_all "$repo" "2026-01-01T10:00:00"
  assert_eq "unknown coordinator task is noted" \
    "note: coordinator task 999 matches no open task" \
    "$(rank_notes "$repo")"
  assert_eq "unknown coordinator task: known ones still rank" \
    "180:coordinator,182:priority high,181:recent" "$(rank_rules "$repo")"
}

test_coordinator_reason_is_one_safe_line() {
  local repo
  repo="$(coord_repo coord-reason)"
  printf '[{"task":"180","reason":"first line | piped\\nsecond line"}]' \
    >"$repo/coord/priorities.json"
  commit_all "$repo" "2026-01-01T10:00:00"
  assert_eq "reason keeps only its first line, with | replaced" \
    "180 | coordinator | coordinator | first line / piped" \
    "$( (cd "$repo" && "$WRAPPER" rank) | head -1)"
}

test_no_coordinator_line_means_no_note() {
  local repo
  repo="$(new_repo no-coord)"
  write_tasks "$repo" "190-ONLY" "# only
## Tasks
- [ ] 1.0 story"
  printf '# project without a coordinator\n' >"$repo/CLAUDE.md"
  commit_all "$repo" "2026-01-01T10:00:00"
  assert_eq "no coordinator line: no note" "" "$(rank_notes "$repo")"
}

run_in() {
  local dir="$1"
  shift
  (cd "$dir" && "$WRAPPER" "$@")
}

test_choose_then_pending_round_trip() {
  local repo
  repo="$(new_repo choices)"
  run_in "$repo" choose --session s1 072 inferred "work in progress"
  assert_eq "pending shows the recorded choice" \
    "072 | inferred | work in progress" "$(run_in "$repo" pending)"
  [ -f "$repo/tmp/embo-next/choices.jsonl" ]
  assert_eq "choices are stored under tmp/embo-next" 0 "$?"
}

test_latest_choice_per_task_wins_sorted_by_task() {
  local repo
  repo="$(new_repo choices-latest)"
  run_in "$repo" choose --session s1 080 request "named in this session"
  run_in "$repo" choose --session s1 070 inferred "first reason"
  run_in "$repo" choose --session s2 070 coordinator "release blocker"
  assert_eq "one line per task, latest wins, sorted by task" \
    "070 | coordinator | release blocker|080 | request | named in this session" \
    "$(run_in "$repo" pending | paste -sd'|' -)"
}

test_choices_from_a_subdirectory_share_the_store() {
  local repo
  repo="$(new_repo choices-subdir)"
  mkdir -p "$repo/tasks/deep"
  run_in "$repo/tasks/deep" choose 090 inferred "from a subfolder"
  assert_eq "a choice made in a subfolder is pending at the root" \
    "090 | inferred | from a subfolder" "$(run_in "$repo" pending)"
}

test_pending_without_choices_is_empty() {
  local repo
  repo="$(new_repo choices-none)"
  assert_eq "pending with no store prints nothing" "" \
    "$(run_in "$repo" pending)"
  run_in "$repo" pending >/dev/null
  assert_eq "pending with no store exits 0" 0 "$?"
}

test_done_empties_the_store() {
  local repo
  repo="$(new_repo choices-done)"
  run_in "$repo" choose 100 inferred "x"
  run_in "$repo" done
  assert_eq "pending after done prints nothing" "" "$(run_in "$repo" pending)"
}

test_choose_reason_is_one_safe_line() {
  local repo
  repo="$(new_repo choices-reason)"
  run_in "$repo" choose 110 coordinator "first | piped
second"
  assert_eq "reason keeps its first line with | replaced" \
    "110 | coordinator | first / piped" "$(run_in "$repo" pending)"
}

test_choose_rejects_bad_input() {
  local repo
  repo="$(new_repo choices-bad)"
  run_in "$repo" choose 2>/dev/null
  assert_eq "choose without arguments exits 2" 2 "$?"
  run_in "$repo" choose abc inferred "x" 2>/dev/null
  assert_eq "choose with a non-number task exits 2" 2 "$?"
  run_in "$repo" choose 120 inferred 2>/dev/null
  assert_eq "choose without a reason exits 2" 2 "$?"
}

TESTS=(
  test_lists_only_open_task_lists
  test_reads_header_fields
  test_missing_fields_are_not_declared
  test_fields_below_tasks_heading_are_ignored
  test_started_flag
  test_no_tasks_dir_gives_empty_list
  test_inferred_blocks_then_started_then_recent
  test_blocks_counts_only_open_tasks
  test_recent_uses_commit_date_and_uncommitted_is_newest
  test_ties_break_by_task_number
  test_active_task_counts_as_started
  test_line_format
  test_order_is_stable_across_clone
  test_priority_beats_inferred
  test_same_priority_uses_inferred_order
  test_unknown_priority_is_ignored_with_note
  test_request_ranks_named_tasks_first
  test_request_matching_no_task_is_noted
  test_coordinator_ranks_first_in_its_order
  test_coordinator_overrides_request_with_note
  test_coordinator_bad_input_is_noted_and_skipped
  test_coordinator_reason_is_one_safe_line
  test_no_coordinator_line_means_no_note
  test_choose_then_pending_round_trip
  test_latest_choice_per_task_wins_sorted_by_task
  test_choices_from_a_subdirectory_share_the_store
  test_pending_without_choices_is_empty
  test_done_empties_the_store
  test_choose_reason_is_one_safe_line
  test_choose_rejects_bad_input
)

for t in "${TESTS[@]}"; do
  "$t"
done

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
