#!/usr/bin/env bash
# Plain-Bash tests for privacy-guard.sh (no framework). Feeds PreToolUse
# payloads to the hook and reads its decision.
# Run: bash plugin/hooks/privacy-guard.test.sh
# Fixture repos live under the project's git-ignored tmp/ and are
# removed on exit. Exits non-zero if any assertion fails.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$HERE/privacy-guard.sh"
LIB="$HERE/../lib/privacy-policy-lib.sh"
TMP_ROOT="$HERE/../../tmp"

PASS=0
FAIL=0
TMP=""

assert_eq() {
  local desc="$1" exp="$2" act="$3"
  if [ "$exp" = "$act" ]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL: %s\n  expected: [%s]\n  actual:   [%s]\n' "$desc" "$exp" "$act"
  fi
}

assert_contains() {
  local desc="$1" needle="$2" hay="$3"
  case "$hay" in
    *"$needle"*) PASS=$((PASS + 1)) ;;
    *)
      FAIL=$((FAIL + 1))
      printf 'FAIL: %s\n  missing: [%s]\n  in:      [%s]\n' "$desc" "$needle" "$hay"
      ;;
  esac
}

assert_not_contains() {
  local desc="$1" needle="$2" hay="$3"
  case "$hay" in
    *"$needle"*)
      FAIL=$((FAIL + 1))
      printf 'FAIL: %s\n  unexpected: [%s]\n  in:         [%s]\n' "$desc" "$needle" "$hay"
      ;;
    *) PASS=$((PASS + 1)) ;;
  esac
}

setup() {
  mkdir -p "$TMP_ROOT"
  TMP="$(cd "$(mktemp -d "$TMP_ROOT/pg-test.XXXXXX")" && pwd -P)"
  export GIT_CEILING_DIRECTORIES="$TMP"
  trap 'rm -rf "$TMP"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  # No real host is ever contacted: gh and curl are stubs that fail.
  mkdir -p "$TMP/bin"
  printf '%s\n' '#!/usr/bin/env bash' 'exit 1' > "$TMP/bin/gh"
  cp "$TMP/bin/gh" "$TMP/bin/curl"
  chmod +x "$TMP/bin/gh" "$TMP/bin/curl"
  PATH="$TMP/bin:$PATH"
}

fixture_git() {
  git -c user.name=fixture -c user.email=fixture@example.invalid \
    -c core.hooksPath=/dev/null "$@"
}

FENCE_OPEN='```privacy-policy'
FENCE_CLOSE='```'

write_policy() {
  local repo="$1"
  shift
  mkdir -p "$repo/.git/embo"
  printf '%s\n' "$FENCE_OPEN" "$@" "$FENCE_CLOSE" > "$repo/.git/embo/privacy-policy.conf"
}

# guard_repo <name> [policy lines...] — repo with an allowed local bare
# remote that already has main; hooks not installed. With no policy
# lines, the policy holds the remote and the private term only.
guard_repo() {
  local repo="$TMP/$1" bare="$TMP/$1-remote.git"
  shift
  mkdir -p "$repo"
  fixture_git -C "$repo" init -q -b main
  git -C "$repo" config user.name fixture
  git -C "$repo" config user.email fixture@example.invalid
  git -C "$repo" config core.hooksPath "$repo/.git/hooks"
  fixture_git -C "$repo" commit -q --allow-empty -m init
  git init -q --bare "$bare"
  git -C "$repo" remote add origin "$bare"
  fixture_git -C "$repo" push -q origin main 2> /dev/null
  write_policy "$repo" 'allowed-remotes:' "  - $bare" 'private-terms:' \
    '  - zebra-codename' "$@"
  REPO="$repo"
  BARE="$bare"
}

stage() {
  local repo="$1" path="$2"
  shift 2
  mkdir -p "$(dirname "$repo/$path")"
  printf '%s\n' "$@" > "$repo/$path"
  fixture_git -C "$repo" add -- "$path"
}

# run_guard <cwd> <command> [extra jq object merged into the payload]
# Sets DECISION (deny | allow), REASON, CONTEXT, ERR.
run_guard() {
  local payload extra="${3:-}"
  [ -n "$extra" ] || extra='{}'
  payload="$(jq -n --arg c "$2" --arg d "$1" --argjson x "$extra" \
    '{session_id:"test", tool_name:"Bash", tool_input:{command:$c}, cwd:$d} + $x')"
  printf '%s' "$payload" | bash "$HOOK" > "$TMP/out" 2> "$TMP/err"
  RC=$?
  ERR="$(cat "$TMP/err")"
  DECISION="$(jq -r '.hookSpecificOutput.permissionDecision // "allow"' "$TMP/out" 2> /dev/null || echo allow)"
  [ -s "$TMP/out" ] || DECISION=allow
  REASON="$(jq -r '.hookSpecificOutput.permissionDecisionReason // ""' "$TMP/out" 2> /dev/null)"
  CONTEXT="$(jq -r '.hookSpecificOutput.additionalContext // ""' "$TMP/out" 2> /dev/null)"
}

fake_github_token() { printf '%s%s' 'ghp_' 'aBcDeFgHiJkLmNoPqRsTuVwXyZ0123456789'; }

# --- 11.1: publish commands are recognized and checked ---------------

test_commit_with_finding_denied() {
  guard_repo g-commit
  stage "$REPO" f.md "zebra-codename"
  run_guard "$REPO" 'git commit -m "add notes"'
  assert_eq "commit: denied" "deny" "$DECISION"
  assert_contains "commit: names the finding" "f.md:1: private-term" "$REASON"
  assert_not_contains "commit: never the matched text" "zebra" "$REASON"
  assert_eq "commit: hook exits 0" "0" "$RC"
}

test_clean_commit_allowed() {
  guard_repo g-clean
  stage "$REPO" f.md "ordinary"
  run_guard "$REPO" 'git commit -m "add notes"'
  assert_eq "clean commit: allowed" "allow" "$DECISION"
}

test_push_with_finding_denied() {
  guard_repo g-push
  stage "$REPO" f.md "zebra-codename"
  fixture_git -C "$REPO" commit -q -m add
  stage "$REPO" f.md "clean"
  fixture_git -C "$REPO" commit -q -m clean
  run_guard "$REPO" 'git push origin HEAD:main'
  assert_eq "push: denied" "deny" "$DECISION"
  assert_contains "push: names the commit finding" "f.md:1: private-term in commit" "$REASON"
}

test_clean_push_allowed() {
  guard_repo g-pushok
  stage "$REPO" f.md "clean"
  fixture_git -C "$REPO" commit -q -m clean
  run_guard "$REPO" 'git push origin main'
  assert_eq "clean push: allowed" "allow" "$DECISION"
}

test_push_to_disallowed_remote_denied() {
  guard_repo g-other
  git -C "$REPO" remote add other "$TMP/elsewhere.git"
  run_guard "$REPO" 'git push other main'
  assert_eq "other remote: denied" "deny" "$DECISION"
  assert_contains "other remote: names it" "remote other: push URL is not on the allowed-remotes list" "$REASON"
}

test_gh_pr_create_title_checked() {
  guard_repo g-pr
  run_guard "$REPO" 'gh pr create --title "Ship zebra-codename" --body "ok"'
  assert_eq "pr create: denied" "deny" "$DECISION"
  assert_contains "pr create: title finding" "message:1: private-term" "$REASON"
}

test_gh_pr_create_checks_the_branch_push() {
  guard_repo g-prpush
  fixture_git -C "$REPO" checkout -q -b feat
  stage "$REPO" f.md "zebra-codename"
  fixture_git -C "$REPO" commit -q -m add
  run_guard "$REPO" 'gh pr create --title "feature" --body "ok"'
  assert_eq "pr create push: denied" "deny" "$DECISION"
  assert_contains "pr create push: commit finding" "f.md:1: private-term in commit" "$REASON"
}

test_gh_pr_merge_and_release_text_checked() {
  guard_repo g-merge
  run_guard "$REPO" 'gh pr merge 12 --squash --body "zebra-codename notes"'
  assert_eq "pr merge: denied" "deny" "$DECISION"
  printf '%s\n' "Release notes" "token $(fake_github_token)" > "$TMP/notes.md"
  run_guard "$REPO" "gh release create v1 --notes-file $TMP/notes.md"
  assert_eq "release: denied" "deny" "$DECISION"
  assert_contains "release: notes file finding" "message:2: secret-format" "$REASON"
}

test_gh_repo_create_push_denied() {
  guard_repo g-repocreate
  run_guard "$REPO" 'gh repo create newrepo --public --source . --push'
  assert_eq "repo create --push: denied" "deny" "$DECISION"
  assert_contains "repo create --push: says what to do" "allowed-remotes" "$REASON"
}

test_unrelated_commands_allowed_silently() {
  guard_repo g-plain
  run_guard "$REPO" 'ls -la && echo done'
  assert_eq "plain: allowed" "allow" "$DECISION"
  assert_eq "plain: no output" "" "$CONTEXT$REASON"
}

test_no_policy_allows() {
  guard_repo g-nopolicy
  rm -f "$REPO/.git/embo/privacy-policy.conf"
  stage "$REPO" f.md "zebra-codename"
  run_guard "$REPO" 'git commit --no-verify -m x'
  assert_eq "no policy: allowed even with a bypass flag" "allow" "$DECISION"
}

# --- 11.3: bypass refusals -------------------------------------------

test_no_verify_denied() {
  guard_repo g-noverify
  stage "$REPO" f.md "clean"
  run_guard "$REPO" 'git commit --no-verify -m x'
  assert_eq "no-verify commit: denied" "deny" "$DECISION"
  assert_contains "no-verify: explained" "--no-verify" "$REASON"
  run_guard "$REPO" 'git commit -nm x'
  assert_eq "commit -n bundle: denied" "deny" "$DECISION"
  run_guard "$REPO" 'git push --no-verify origin main'
  assert_eq "no-verify push: denied" "deny" "$DECISION"
  run_guard "$REPO" 'git push -n origin main'
  assert_eq "push -n is a dry run: allowed" "allow" "$DECISION"
}

test_hooks_path_change_denied() {
  guard_repo g-hookspath
  run_guard "$REPO" 'git config core.hooksPath /dev/null'
  assert_eq "config hooksPath: denied" "deny" "$DECISION"
  run_guard "$REPO" 'git config --unset core.hooksPath'
  assert_eq "unset hooksPath: denied" "deny" "$DECISION"
  run_guard "$REPO" 'git -c core.hooksPath=/dev/null commit -m x'
  assert_eq "-c hooksPath: denied" "deny" "$DECISION"
  run_guard "$REPO" 'git config --get core.hooksPath'
  assert_eq "reading hooksPath: allowed" "allow" "$DECISION"
}

test_unapproved_remote_denied() {
  guard_repo g-remote
  run_guard "$REPO" 'git remote add other git@example.invalid:x/y.git'
  assert_eq "remote add other: denied" "deny" "$DECISION"
  run_guard "$REPO" "git remote add mirror $BARE"
  assert_eq "remote add allowed URL: allowed" "allow" "$DECISION"
  run_guard "$REPO" 'git remote set-url --push origin git@example.invalid:x/y.git'
  assert_eq "set-url to other: denied" "deny" "$DECISION"
}

# --- 11.5: host API writes -------------------------------------------

test_gh_api_writes_denied_reads_allowed() {
  guard_repo g-api
  run_guard "$REPO" 'gh api repos/o/r/issues -f title=x'
  assert_eq "gh api -f: denied" "deny" "$DECISION"
  run_guard "$REPO" 'gh api -X PATCH repos/o/r'
  assert_eq "gh api -X PATCH: denied" "deny" "$DECISION"
  run_guard "$REPO" 'gh api --method=DELETE repos/o/r'
  assert_eq "gh api --method=DELETE: denied" "deny" "$DECISION"
  run_guard "$REPO" 'gh api repos/o/r'
  assert_eq "gh api GET: allowed" "allow" "$DECISION"
  run_guard "$REPO" 'gh api -X GET search/issues -f q=bug'
  assert_eq "gh api explicit GET with fields: allowed" "allow" "$DECISION"
  run_guard "$REPO" "gh api graphql -f query='mutation { addStar(input:{}) { clientMutationId } }'"
  assert_eq "gh api graphql mutation: denied" "deny" "$DECISION"
  run_guard "$REPO" "gh api graphql -f query='{ viewer { login } }'"
  assert_eq "gh api graphql query: allowed" "allow" "$DECISION"
}

test_curl_to_host_api_denied() {
  guard_repo g-curl
  run_guard "$REPO" 'curl -s -X POST https://api.github.com/repos/o/r/issues -d @body.json'
  assert_eq "curl to the GitHub API: denied" "deny" "$DECISION"
  run_guard "$REPO" 'curl -s https://example.invalid/page'
  assert_eq "curl elsewhere: allowed" "allow" "$DECISION"
}

# --- 11.7: fail open on its own errors -------------------------------

test_internal_error_allows_with_note() {
  guard_repo g-broken
  stage "$REPO" f.md "zebra-codename"
  printf 'not an index' > "$REPO/.git/index"
  run_guard "$REPO" 'git commit -m x'
  assert_eq "broken repo state: allowed" "allow" "$DECISION"
  assert_contains "broken repo state: noted" "could not run" "$CONTEXT"
  printf 'not json' | bash "$HOOK" > "$TMP/out" 2> /dev/null
  assert_eq "non-JSON payload: exit 0" "0" "$?"
  assert_eq "non-JSON payload: no decision" "" "$(cat "$TMP/out")"
}

# --- 11.8: subagent calls get the same treatment ---------------------

test_subagent_push_denied() {
  guard_repo g-sub
  stage "$REPO" f.md "zebra-codename"
  fixture_git -C "$REPO" commit -q -m add
  run_guard "$REPO" 'git push origin main' '{"agent_id":"sub-1","agent_type":"general-purpose"}'
  assert_eq "subagent push: denied" "deny" "$DECISION"
}

# --- 11.10: message text from flags and files ------------------------

test_commit_message_text_and_file_checked() {
  guard_repo g-msg
  stage "$REPO" f.md "clean"
  run_guard "$REPO" 'git commit -m "zebra-codename release"'
  assert_eq "commit -m: denied" "deny" "$DECISION"
  assert_contains "commit -m: finding" "message:1: private-term" "$REASON"
  printf '%s\n' "subject" "token $(fake_github_token)" > "$TMP/msg.txt"
  run_guard "$REPO" "git commit -F $TMP/msg.txt"
  assert_eq "commit -F: denied" "deny" "$DECISION"
  assert_contains "commit -F: finding" "message:2: secret-format" "$REASON"
  printf '%s\n' "body" "zebra-codename" > "$TMP/body.md"
  run_guard "$REPO" "gh pr create --title ok --body-file $TMP/body.md"
  assert_contains "pr --body-file: finding" "message:2: private-term" "$REASON"
  run_guard "$REPO" 'gh release create v1 --notes "zebra-codename"'
  assert_eq "release --notes: denied" "deny" "$DECISION"
}

# --- 11.13: hook state reported before a commit or push --------------

test_hook_state_noted_when_missing() {
  guard_repo g-state
  stage "$REPO" f.md "clean"
  run_guard "$REPO" 'git commit -m x'
  assert_eq "no hooks: still allowed" "allow" "$DECISION"
  assert_contains "no hooks: noted" "pushes from your own terminal are not checked" "$CONTEXT"
  (cd "$REPO" && . "$LIB" && ppl_install_hooks > /dev/null 2>&1)
  run_guard "$REPO" 'git commit -m x'
  assert_not_contains "hooks installed: no note" "not checked" "$CONTEXT"
}

test_stage_and_commit_in_one_call_without_hooks() {
  guard_repo g-addcommit
  printf 'clean\n' > "$REPO/f.md"
  run_guard "$REPO" 'git add f.md && git commit -m x'
  assert_eq "add && commit, no hooks: denied" "deny" "$DECISION"
  assert_contains "add && commit: rewrite hint" "separate call" "$REASON"
  run_guard "$REPO" 'git commit -am x'
  assert_eq "commit -a, no hooks: denied" "deny" "$DECISION"
  (cd "$REPO" && . "$LIB" && ppl_install_hooks > /dev/null 2>&1)
  run_guard "$REPO" 'git add f.md && git commit -m x'
  assert_eq "add && commit, hooks installed: allowed" "allow" "$DECISION"
}

# --- 11.15: cost on an ordinary command ------------------------------

test_cost_on_non_git_command() {
  local i t ms sorted median TIMEFORMAT=%R payload
  local times=()
  payload="$(jq -n --arg d "$TMP" '{tool_name:"Bash", tool_input:{command:"ls -la src"}, cwd:$d}')"
  for i in 1 2 3 4 5 6 7 8 9; do
    { time (printf '%s' "$payload" | bash "$HOOK" > /dev/null 2>&1); } 2> "$TMP/time"
    t="$(cat "$TMP/time")"
    ms="${t/./}"
    times[${#times[@]}]=$((10#$ms))
  done
  sorted="$(printf '%s\n' "${times[@]}" | sort -n)"
  median="$(printf '%s\n' "$sorted" | sed -n 5p)"
  printf 'perf: privacy-guard on a non-git command: median %s ms\n' "$median"
  assert_eq "cost: median under 50 ms" "yes" \
    "$([ "$median" -lt 50 ] && echo yes || echo "no ($median ms)")"
}

# --- first agent commit of a session carries the repo-start report ---

test_first_commit_of_session_reports() {
  guard_repo g-report
  stage "$REPO" f.md "clean"
  run_guard "$REPO" 'git commit -m x' '{"session_id":"s-one"}'
  assert_contains "session report: first commit" "privacy: privacy policy present" "$CONTEXT"
  run_guard "$REPO" 'git commit -m x' '{"session_id":"s-one"}'
  assert_not_contains "session report: not repeated" "privacy: privacy policy" "$CONTEXT"
  run_guard "$REPO" 'git commit -m x' '{"session_id":"s-two"}'
  assert_contains "session report: new session" "privacy: privacy policy present" "$CONTEXT"
}

test_first_commit_reports_without_policy() {
  guard_repo g-report-none
  rm -f "$REPO/.git/embo/privacy-policy.conf"
  stage "$REPO" f.md "clean"
  run_guard "$REPO" 'git commit -m x' '{"session_id":"s-none"}'
  assert_eq "no policy report: allowed" "allow" "$DECISION"
  assert_contains "no policy report: says so" "no privacy policy" "$CONTEXT"
}

# --- git -C: judged in the repository the command acts on ------------

test_git_dash_c_push_judged_in_target_repo() {
  local elsewhere="$TMP/not-a-repo"
  guard_repo g-dashc
  stage "$REPO" f.md "zebra-codename"
  fixture_git -C "$REPO" commit -q -m add
  mkdir -p "$elsewhere"
  run_guard "$elsewhere" "git -C $REPO push origin main"
  assert_eq "git -C push from a non-repo folder: denied" "deny" "$DECISION"
  assert_contains "git -C push: target repo's finding" "f.md:1: private-term in commit" "$REASON"
}

test_git_dash_c_commit_from_repo_without_policy() {
  local plain="$TMP/g-dashc-plain"
  guard_repo g-dashc-commit
  stage "$REPO" f.md "zebra-codename"
  mkdir -p "$plain"
  fixture_git -C "$plain" init -q
  run_guard "$plain" "git -C $REPO commit -m x"
  assert_eq "git -C commit from a repo with no policy: denied" "deny" "$DECISION"
  assert_contains "git -C commit: target repo's finding" "f.md:1: private-term" "$REASON"
}

test_git_dash_c_to_repo_without_policy_allowed() {
  local plain="$TMP/g-dashc-nopolicy"
  guard_repo g-dashc-host
  mkdir -p "$plain"
  fixture_git -C "$plain" init -q
  printf 'zebra-codename\n' > "$plain/f.md"
  fixture_git -C "$plain" add f.md
  run_guard "$REPO" "git -C $plain commit -m x"
  assert_eq "git -C into a repo with no policy: allowed" "allow" "$DECISION"
}

TESTS=(
  test_git_dash_c_push_judged_in_target_repo
  test_git_dash_c_commit_from_repo_without_policy
  test_git_dash_c_to_repo_without_policy_allowed
  test_first_commit_of_session_reports
  test_first_commit_reports_without_policy
  test_commit_with_finding_denied
  test_clean_commit_allowed
  test_push_with_finding_denied
  test_clean_push_allowed
  test_push_to_disallowed_remote_denied
  test_gh_pr_create_title_checked
  test_gh_pr_create_checks_the_branch_push
  test_gh_pr_merge_and_release_text_checked
  test_gh_repo_create_push_denied
  test_unrelated_commands_allowed_silently
  test_no_policy_allows
  test_no_verify_denied
  test_hooks_path_change_denied
  test_unapproved_remote_denied
  test_gh_api_writes_denied_reads_allowed
  test_curl_to_host_api_denied
  test_internal_error_allows_with_note
  test_subagent_push_denied
  test_commit_message_text_and_file_checked
  test_hook_state_noted_when_missing
  test_stage_and_commit_in_one_call_without_hooks
  test_cost_on_non_git_command
)

main() {
  local t
  setup
  for t in "${TESTS[@]}"; do
    "$t"
  done
  printf 'privacy-guard: %d passed, %d failed\n' "$PASS" "$FAIL"
  [ "$FAIL" -eq 0 ]
}

main "$@"
