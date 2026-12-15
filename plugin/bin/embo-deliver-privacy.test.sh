#!/usr/bin/env bash
# Plain-Bash tests for the privacy checks inside embo-deliver.
# Run: bash plugin/bin/embo-deliver-privacy.test.sh
# Pushes go to a local bare repository; gh is a stub that records its
# calls. Fixture repos live under the project's git-ignored tmp/ and are
# removed on exit. Exits non-zero if any assertion fails.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HERE/embo-deliver"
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
  TMP="$(cd "$(mktemp -d "$TMP_ROOT/edp-test.XXXXXX")" && pwd -P)"
  export GIT_CEILING_DIRECTORIES="$TMP"
  trap 'rm -rf "$TMP"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  mkdir -p "$TMP/bin"
  printf '%s\n' '#!/usr/bin/env bash' \
    "printf '%s\n' \"\$*\" >> \"$TMP/gh-calls\"" \
    'case "$1 $2" in' \
    '  "pr list") exit 0 ;;' \
    '  "release view") exit 1 ;;' \
    '  "repo view") exit 1 ;;' \
    'esac' \
    'exit 0' > "$TMP/bin/gh"
  chmod +x "$TMP/bin/gh"
  PATH="$TMP/bin:$PATH"
}

fixture_git() {
  git -c user.name=fixture -c user.email=fixture@example.invalid \
    -c core.hooksPath=/dev/null "$@"
}

FENCE_OPEN='```privacy-policy'
FENCE_CLOSE='```'

write_policy() {
  mkdir -p "$REPO/.git/embo"
  printf '%s\n' "$FENCE_OPEN" "$@" "$FENCE_CLOSE" > "$REPO/.git/embo/privacy-policy.conf"
}

# deliver_repo <name> — branch feat with one commit, already on a local
# bare origin (main and feat); policy allows only that origin and holds
# the private term "zebra-codename"; no git hooks installed.
deliver_repo() {
  REPO="$TMP/$1"
  BARE="$TMP/$1-remote.git"
  mkdir -p "$REPO"
  fixture_git -C "$REPO" init -q -b feat
  git -C "$REPO" config user.name fixture
  git -C "$REPO" config user.email fixture@example.invalid
  git -C "$REPO" config core.hooksPath "$REPO/.git/hooks"
  printf 'start\n' > "$REPO/base.md"
  fixture_git -C "$REPO" add base.md
  fixture_git -C "$REPO" commit -q -m init
  git init -q --bare "$BARE"
  git -C "$REPO" remote add origin "$BARE"
  fixture_git -C "$REPO" push -q origin feat feat:main 2> /dev/null
  write_policy 'allowed-remotes:' "  - $BARE" 'private-terms:' '  - zebra-codename'
  rm -f "$TMP/gh-calls"
}

# deliver <plan text> — runs embo-deliver from the repo; sets RC, OUT.
deliver() {
  printf '%s\n' "$1" > "$TMP/plan.txt"
  OUT="$(cd "$REPO" && bash "$BIN" --plan "$TMP/plan.txt" 2>&1)"
  RC=$?
}

remote_feat() {
  git -C "$BARE" rev-parse feat
}

commits() {
  git -C "$REPO" rev-list --count HEAD
}

gh_calls() {
  if [ -f "$TMP/gh-calls" ]; then cat "$TMP/gh-calls"; fi
}

# --- 12.1 / 12.2: the commit step ------------------------------------

test_commit_with_finding_refused() {
  local before
  deliver_repo d-commit
  before="$(commits)"
  printf 'zebra-codename\n' > "$REPO/a.md"
  deliver 'branch: feat
mode: push
file: a.md
message:
docs: add notes'
  assert_eq "commit: exit 10" "10" "$RC"
  assert_contains "commit: finding shown" "a.md:1: private-term" "$OUT"
  assert_contains "commit: says what state it left" "nothing committed" "$OUT"
  assert_eq "commit: no commit made" "$before" "$(commits)"
}

test_commit_message_refused_before_any_change() {
  local before
  deliver_repo d-message
  before="$(commits)"
  printf 'ordinary\n' > "$REPO/a.md"
  deliver 'branch: feat
mode: push
file: a.md
message:
docs: notes on zebra-codename'
  assert_eq "message: exit 10" "10" "$RC"
  assert_contains "message: finding" "message:1: private-term" "$OUT"
  assert_contains "message: nothing changed" "nothing changed" "$OUT"
  assert_eq "message: no commit" "$before" "$(commits)"
  assert_eq "message: file not staged" "" "$(git -C "$REPO" diff --cached --name-only)"
}

# --- 12.3 / 12.4: the push steps -------------------------------------

test_push_of_earlier_commit_refused() {
  local before_remote
  deliver_repo d-push
  before_remote="$(remote_feat)"
  printf 'zebra-codename\n' > "$REPO/old.md"
  fixture_git -C "$REPO" add old.md
  fixture_git -C "$REPO" commit -q -m "earlier local work"
  printf 'ordinary\n' > "$REPO/a.md"
  deliver 'branch: feat
mode: push
file: a.md
message:
docs: add notes'
  assert_eq "push: exit 10" "10" "$RC"
  assert_contains "push: earlier commit finding" "old.md:1: private-term in commit" "$OUT"
  assert_contains "push: says it committed locally" "committed locally" "$OUT"
  assert_eq "push: remote unchanged" "$before_remote" "$(remote_feat)"
}

test_push_to_disallowed_remote_refused() {
  local before_remote
  deliver_repo d-remote
  before_remote="$(remote_feat)"
  write_policy 'allowed-remotes:' '  - git@example.invalid:team/other.git'
  printf 'ordinary\n' > "$REPO/a.md"
  deliver 'branch: feat
mode: push
file: a.md
message:
docs: add notes'
  assert_eq "remote: exit 10" "10" "$RC"
  assert_contains "remote: named" "remote origin: push URL is not on the allowed-remotes list" "$OUT"
  assert_eq "remote: nothing pushed" "$before_remote" "$(remote_feat)"
}

test_clean_delivery_passes() {
  deliver_repo d-clean
  printf 'ordinary\n' > "$REPO/a.md"
  deliver 'branch: feat
mode: push
file: a.md
message:
docs: add notes'
  assert_eq "clean: exit 0" "0" "$RC"
  assert_contains "clean: commit check reported" "privacy check passed: commit" "$OUT"
  assert_contains "clean: push check reported" "privacy check passed: push" "$OUT"
  assert_eq "clean: pushed" "$(git -C "$REPO" rev-parse HEAD)" "$(remote_feat)"
}

# --- 12.5 / 12.6: PR and release text --------------------------------

test_pr_text_refused_before_any_change() {
  deliver_repo d-pr
  printf 'ordinary\n' > "$REPO/a.md"
  deliver 'branch: feat
mode: pr
base: main
file: a.md
message:
feat: add notes

The zebra-codename work.'
  assert_eq "pr text: exit 10" "10" "$RC"
  assert_contains "pr text: finding in the body" "message:3: private-term" "$OUT"
  assert_eq "pr text: gh never called" "" "$(gh_calls)"
}

test_release_notes_refused_before_any_change() {
  deliver_repo d-relnotes
  printf 'ordinary\n' > "$REPO/a.md"
  deliver 'branch: feat
mode: release
base: main
version: 1.0.0
file: a.md
message:
chore: release 1.0.0
release-notes:
Ships the zebra-codename features.'
  assert_eq "release notes: exit 10" "10" "$RC"
  assert_contains "release notes: finding" "private-term" "$OUT"
  assert_eq "release notes: gh never called" "" "$(gh_calls)"
}

test_release_tag_push_checked() {
  deliver_repo d-release
  printf 'ordinary\n' > "$REPO/a.md"
  deliver 'branch: feat
mode: release
base: main
version: 1.0.0
file: a.md
message:
chore: release 1.0.0
release-notes:
Ships the notes feature.'
  assert_eq "release: exit 0" "0" "$RC"
  assert_contains "release: tag push checked" "privacy check passed: tag v1.0.0 push" "$OUT"
  assert_eq "release: tag on the remote" "yes" \
    "$(git -C "$BARE" rev-parse -q --verify refs/tags/v1.0.0 > /dev/null && echo yes || echo no)"
  assert_contains "release: release created" "release create v1.0.0" "$(gh_calls)"
}

# --- 12.7: an internal error is visible, not a silent pass -----------

test_internal_error_stops_delivery() {
  local before
  deliver_repo d-internal
  before="$(commits)"
  write_policy 'allowed-remotes:' "  - $BARE" 'author-email: ^fixture@example\.invalid$'
  git -C "$REPO" config --unset user.email
  git -C "$REPO" config user.useConfigOnly true
  mkdir -p "$TMP/emptyhome"
  printf 'ordinary\n' > "$REPO/a.md"
  printf '%s\n' 'branch: feat' 'mode: push' 'file: a.md' 'message:' 'docs: add notes' \
    > "$TMP/plan.txt"
  OUT="$(cd "$REPO" && HOME="$TMP/emptyhome" GIT_CONFIG_NOSYSTEM=1 \
    bash "$BIN" --plan "$TMP/plan.txt" 2>&1)"
  RC=$?
  assert_eq "internal: exit 10" "10" "$RC"
  assert_contains "internal: says it failed internally" "failed internally" "$OUT"
  assert_eq "internal: no commit" "$before" "$(commits)"
}

test_missing_library_with_policy_stops_delivery() {
  local copy="$TMP/plugin-copy"
  deliver_repo d-nolib
  mkdir -p "$copy/bin"
  cp "$BIN" "$copy/bin/embo-deliver"
  printf 'ordinary\n' > "$REPO/a.md"
  printf '%s\n' 'branch: feat' 'mode: push' 'file: a.md' 'message:' 'docs: add notes' \
    > "$TMP/plan.txt"
  OUT="$(cd "$REPO" && bash "$copy/bin/embo-deliver" --plan "$TMP/plan.txt" 2>&1)"
  RC=$?
  assert_eq "no library: exit 10" "10" "$RC"
  assert_contains "no library: explained" "privacy checker library is missing" "$OUT"
}

# --- 12.8 / 12.9: hook state before a push ---------------------------

test_hook_state_reported_before_push() {
  deliver_repo d-hookstate
  printf 'ordinary\n' > "$REPO/a.md"
  deliver 'branch: feat
mode: push
file: a.md
message:
docs: add notes'
  assert_contains "hook state: missing reported" "privacy hooks: missing" "$OUT"
  (cd "$REPO" && . "$LIB" && ppl_install_hooks > /dev/null 2>&1)
  printf 'more\n' >> "$REPO/a.md"
  deliver 'branch: feat
mode: push
file: a.md
message:
docs: more notes'
  assert_eq "hook state: delivery with hooks passes" "0" "$RC"
  assert_not_contains "hook state: installed, no warning" "privacy hooks:" "$OUT"
}

test_no_policy_delivers_with_one_notice() {
  deliver_repo d-nopolicy
  rm -f "$REPO/.git/embo/privacy-policy.conf"
  printf 'zebra-codename\n' > "$REPO/a.md"
  deliver 'branch: feat
mode: push
file: a.md
message:
docs: add notes'
  assert_eq "no policy: delivered" "0" "$RC"
  assert_eq "no policy: one notice" "1" "$(printf '%s\n' "$OUT" | grep -c 'no privacy policy')"
}

TESTS=(
  test_commit_with_finding_refused
  test_commit_message_refused_before_any_change
  test_push_of_earlier_commit_refused
  test_push_to_disallowed_remote_refused
  test_clean_delivery_passes
  test_pr_text_refused_before_any_change
  test_release_notes_refused_before_any_change
  test_release_tag_push_checked
  test_internal_error_stops_delivery
  test_missing_library_with_policy_stops_delivery
  test_hook_state_reported_before_push
  test_no_policy_delivers_with_one_notice
)

main() {
  local t
  setup
  for t in "${TESTS[@]}"; do
    "$t"
  done
  printf 'embo-deliver privacy: %d passed, %d failed\n' "$PASS" "$FAIL"
  [ "$FAIL" -eq 0 ]
}

main "$@"
