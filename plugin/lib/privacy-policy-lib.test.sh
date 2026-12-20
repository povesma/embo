#!/usr/bin/env bash
# Plain-Bash unit tests for privacy-policy-lib.sh (no framework).
# Run: bash plugin/lib/privacy-policy-lib.test.sh
# Fixture repos live under the project's git-ignored tmp/ and are
# removed on exit. Exits non-zero if any assertion fails.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB="$HERE/privacy-policy-lib.sh"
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
  TMP="$(cd "$(mktemp -d "$TMP_ROOT/ppl-test.XXXXXX")" && pwd -P)"
  export GIT_CEILING_DIRECTORIES="$TMP"
  trap 'rm -rf "$TMP"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
}

fixture_git() {
  git -c user.name=fixture -c user.email=fixture@example.invalid \
    -c core.hooksPath=/dev/null "$@"
}

make_repo() {
  local dir="$1"
  mkdir -p "$dir"
  fixture_git -C "$dir" init -q
  git -C "$dir" config user.name fixture
  git -C "$dir" config user.email fixture@example.invalid
  fixture_git -C "$dir" commit -q --allow-empty -m init
}

# stage_file <repo> <path> <line>... — writes the lines and stages them.
stage_file() {
  local repo="$1" path="$2"
  shift 2
  mkdir -p "$(dirname "$repo/$path")"
  printf '%s\n' "$@" > "$repo/$path"
  fixture_git -C "$repo" add -- "$path"
}

commit_all() {
  fixture_git -C "$1" commit -q -m "$2"
}

# Runs ppl_check_commit inside $1; sets RC, OUT (stdout), ERR (stderr).
check_commit_in() {
  local here="$PWD"
  cd "$1" || return
  ppl_check_commit > "$TMP/stdout" 2> "$TMP/stderr"
  RC=$?
  cd "$here" || return
  OUT="$(cat "$TMP/stdout")"
  ERR="$(cat "$TMP/stderr")"
}

# Secret-shaped strings are assembled at run time so this source file
# never holds one whole: scanners and this checker would flag it.
fake_aws_key() { printf '%s%s' 'AKIA' 'ABCDEFGHIJKLMNOP'; }
fake_github_token() { printf '%s%s' 'ghp_' 'aBcDeFgHiJkLmNoPqRsTuVwXyZ0123456789'; }
fake_key_header() { printf '%s%s' '-----BEGIN RSA ' 'PRIVATE KEY-----'; }
fake_commit_hash() { printf '%s%s' '0123456789abcdef0123' '456789abcdef01234567'; }
fake_sha256() { printf '%s%s' "$(fake_commit_hash)" '0123456789abcdef01234567'; }
fake_mac_home() { printf '%s%s' '/Users' '/alice/project'; }
fake_linux_home() { printf '%s%s' '/home' '/bob/src'; }
fake_windows_home() { printf '%s%s' 'C:\Users' '\carol\file.txt'; }

# Puts stub gh/curl first on PATH; each stub leaves a marker if run.
stub_network() {
  mkdir -p "$TMP/bin"
  printf '%s\n' '#!/usr/bin/env bash' ": > \"$TMP/network-called\"" > "$TMP/bin/gh"
  cp "$TMP/bin/gh" "$TMP/bin/curl"
  chmod +x "$TMP/bin/gh" "$TMP/bin/curl"
  rm -f "$TMP/network-called"
  STUB_OLD_PATH="$PATH"
  PATH="$TMP/bin:$PATH"
}

unstub_network() {
  PATH="$STUB_OLD_PATH"
}

test_policy_path_in_plain_repo() {
  local repo="$TMP/plain" out
  make_repo "$repo"
  out="$(cd "$repo" && ppl_policy_path)"
  assert_eq "policy path in a plain repo" \
    "$repo/.git/embo/privacy-policy.conf" "$out"
}

test_policy_dir_in_plain_repo() {
  local repo="$TMP/plain-dir" out
  make_repo "$repo"
  out="$(cd "$repo" && ppl_policy_path dir)"
  assert_eq "policy dir in a plain repo" "$repo/.git/embo" "$out"
}

test_policy_path_same_from_worktree() {
  local repo="$TMP/main" wt="$TMP/linked" out
  make_repo "$repo"
  fixture_git -C "$repo" worktree add -q -b side "$wt"
  out="$(cd "$wt" && ppl_policy_path)"
  assert_eq "policy path from a linked worktree is the main repo's" \
    "$repo/.git/embo/privacy-policy.conf" "$out"
}

test_policy_path_outside_repo_fails() {
  local dir="$TMP/norepo" out rc
  mkdir -p "$dir"
  out="$(cd "$dir" && ppl_policy_path)"
  rc=$?
  assert_eq "outside a repo: non-zero exit" "1" "$rc"
  assert_eq "outside a repo: no output" "" "$out"
}

FENCE_OPEN='```privacy-policy'
FENCE_CLOSE='```'

write_policy() {
  local repo="$1"; shift
  mkdir -p "$repo/.git/embo"
  printf '%s\n' "$@" > "$repo/.git/embo/privacy-policy.conf"
}

# Runs ppl_read_policy inside $1; sets RC and ERR (stderr text).
read_policy_in() {
  local here="$PWD"
  cd "$1" || return
  ppl_read_policy 2> "$TMP/stderr"
  RC=$?
  cd "$here" || return
  ERR="$(cat "$TMP/stderr")"
}

test_read_policy_missing_reports_one_line() {
  local repo="$TMP/nopolicy"
  make_repo "$repo"
  read_policy_in "$repo"
  assert_eq "missing policy: returns 1" "1" "$RC"
  assert_contains "missing policy: says so" "no privacy policy" "$ERR"
  assert_eq "missing policy: exactly one line" "1" \
    "$(printf '%s\n' "$ERR" | grep -c .)"
}

test_read_policy_valid_block() {
  local repo="$TMP/valid"
  make_repo "$repo"
  write_policy "$repo" \
    'Notes outside the fence are ignored: visibility: public' \
    "$FENCE_OPEN" \
    '# a comment' \
    'visibility: private' \
    'allowed-remotes:' \
    '  - git@example.invalid:team/app.git' \
    '  - https://example.invalid/team/' \
    'author-email: ^dev@example\.invalid$' \
    'commit-hashes: block' \
    'never-publish:' \
    '  - notes/' \
    '  - config/local.yaml' \
    'private-terms:' \
    '  - project-(alpha|beta)' \
    "$FENCE_CLOSE" \
    'never-publish:' \
    '  - after-the-fence/'
  read_policy_in "$repo"
  assert_eq "valid: returns 0" "0" "$RC"
  assert_eq "valid: no messages" "" "$ERR"
  assert_eq "valid: visibility" "private" "$PPL_VISIBILITY"
  assert_eq "valid: author email" '^dev@example\.invalid$' "$PPL_AUTHOR_EMAIL"
  assert_eq "valid: commit-hashes" "block" "$PPL_COMMIT_HASHES"
  assert_eq "valid: remotes" \
    "git@example.invalid:team/app.git|https://example.invalid/team/" \
    "$(IFS='|'; printf '%s' "${PPL_ALLOWED_REMOTES[*]}")"
  assert_eq "valid: never-publish (lines after the fence ignored)" \
    "notes/|config/local.yaml" \
    "$(IFS='|'; printf '%s' "${PPL_NEVER_PUBLISH[*]}")"
  assert_eq "valid: private terms" "project-(alpha|beta)" \
    "${PPL_PRIVATE_TERMS[*]}"
}

test_read_policy_commit_hashes_defaults_to_report() {
  local repo="$TMP/defaults"
  make_repo "$repo"
  write_policy "$repo" "$FENCE_OPEN" 'visibility: public' "$FENCE_CLOSE"
  read_policy_in "$repo"
  assert_eq "defaults: returns 0" "0" "$RC"
  assert_eq "defaults: commit-hashes is report" "report" "$PPL_COMMIT_HASHES"
}

test_read_policy_errors_reported_not_blocking() {
  local repo="$TMP/errors"
  make_repo "$repo"
  write_policy "$repo" \
    "$FENCE_OPEN" \
    '  - stray-item' \
    'visibility: sometimes' \
    'commit-hashes: maybe' \
    'colour: blue' \
    'never-publish:' \
    '  - /abs/secret-marker-one' \
    '  - docs/../secret-marker-two' \
    '  - build/*.log' \
    '  - keep/' \
    'private-terms:' \
    '  - unclosed(secret-marker-three' \
    '  - fine-term' \
    'this line is not yaml' \
    "$FENCE_CLOSE"
  read_policy_in "$repo"
  assert_eq "errors: still returns 0" "0" "$RC"
  assert_contains "errors: stray list item" "line 2:" "$ERR"
  assert_contains "errors: bad visibility" "line 3:" "$ERR"
  assert_contains "errors: bad commit-hashes" "line 4:" "$ERR"
  assert_contains "errors: unknown key" "line 5:" "$ERR"
  assert_contains "errors: absolute path" "line 7:" "$ERR"
  assert_contains "errors: dot-dot path" "line 8:" "$ERR"
  assert_contains "errors: glob path" "line 9:" "$ERR"
  assert_contains "errors: invalid regex" "line 12:" "$ERR"
  assert_contains "errors: unrecognized line" "line 14:" "$ERR"
  assert_not_contains "errors: never echo entry text" "secret-marker" "$ERR"
  assert_eq "errors: bad visibility left unset" "" "$PPL_VISIBILITY"
  assert_eq "errors: bad commit-hashes falls back to report" "report" \
    "$PPL_COMMIT_HASHES"
  assert_eq "errors: only the valid path kept" "keep/" \
    "${PPL_NEVER_PUBLISH[*]}"
  assert_eq "errors: only the valid term kept" "fine-term" \
    "${PPL_PRIVATE_TERMS[*]}"
}

test_read_policy_missing_closing_fence() {
  local repo="$TMP/unclosed"
  make_repo "$repo"
  write_policy "$repo" "$FENCE_OPEN" 'never-publish:' '  - notes/'
  read_policy_in "$repo"
  assert_eq "unclosed: returns 0" "0" "$RC"
  assert_contains "unclosed: reported" "closing fence" "$ERR"
  assert_eq "unclosed: entries still loaded" "notes/" "${PPL_NEVER_PUBLISH[*]}"
}

test_read_policy_no_block() {
  local repo="$TMP/noblock"
  make_repo "$repo"
  write_policy "$repo" 'never-publish:' '  - notes/'
  read_policy_in "$repo"
  assert_eq "no block: returns 1" "1" "$RC"
  assert_contains "no block: reported" "no privacy-policy block" "$ERR"
  assert_eq "no block: nothing loaded" "" "${PPL_NEVER_PUBLISH[*]:-}"
}

test_read_policy_resets_between_calls() {
  local a="$TMP/first" b="$TMP/second"
  make_repo "$a"
  make_repo "$b"
  write_policy "$a" "$FENCE_OPEN" 'never-publish:' '  - notes/' "$FENCE_CLOSE"
  write_policy "$b" "$FENCE_OPEN" 'visibility: public' "$FENCE_CLOSE"
  read_policy_in "$a"
  read_policy_in "$b"
  assert_eq "reset: previous list cleared" "" "${PPL_NEVER_PUBLISH[*]:-}"
  assert_eq "reset: new value read" "public" "$PPL_VISIBILITY"
}

in_repo() {
  local here="$PWD" rc
  cd "$1" || return
  shift
  "$@"
  rc=$?
  cd "$here" || return
  return $rc
}

test_cache_put_then_get() {
  local repo="$TMP/cache" out
  make_repo "$repo"
  in_repo "$repo" ppl_cache_put "git@example.invalid:a/b.git" private true public 1000
  out="$(in_repo "$repo" ppl_cache_get "git@example.invalid:a/b.git")"
  assert_eq "cache: visibility" "private" "$(printf '%s' "$out" | jq -r .visibility)"
  assert_eq "cache: isFork" "true" "$(printf '%s' "$out" | jq -r .isFork)"
  assert_eq "cache: parent visibility" "public" \
    "$(printf '%s' "$out" | jq -r .parentVisibility)"
  assert_eq "cache: checkedAt" "1000" "$(printf '%s' "$out" | jq -r .checkedAt)"
}

test_cache_keeps_other_urls_and_overwrites_same() {
  local repo="$TMP/cache2" one two
  make_repo "$repo"
  in_repo "$repo" ppl_cache_put "https://example.invalid/one" public false "" 1
  in_repo "$repo" ppl_cache_put "https://example.invalid/two" private false "" 2
  in_repo "$repo" ppl_cache_put "https://example.invalid/one" private false "" 3
  one="$(in_repo "$repo" ppl_cache_get "https://example.invalid/one")"
  two="$(in_repo "$repo" ppl_cache_get "https://example.invalid/two")"
  assert_eq "cache: same url overwritten" "3" "$(printf '%s' "$one" | jq -r .checkedAt)"
  assert_eq "cache: other url kept" "2" "$(printf '%s' "$two" | jq -r .checkedAt)"
  assert_eq "cache: no parent stored as null" "null" \
    "$(printf '%s' "$two" | jq -r .parentVisibility)"
}

test_cache_get_unknown_or_corrupt() {
  local repo="$TMP/cache3" rc
  make_repo "$repo"
  in_repo "$repo" ppl_cache_get "https://example.invalid/none" > /dev/null
  rc=$?
  assert_eq "cache: no file returns 1" "1" "$rc"
  mkdir -p "$repo/.git/embo"
  printf 'not json' > "$repo/.git/embo/remote-cache.json"
  in_repo "$repo" ppl_cache_get "https://example.invalid/none" > /dev/null 2>&1
  rc=$?
  assert_eq "cache: corrupt file returns 1" "1" "$rc"
  in_repo "$repo" ppl_cache_put "https://example.invalid/new" public false "" 5 2> /dev/null
  assert_eq "cache: put replaces a corrupt file" "5" \
    "$(in_repo "$repo" ppl_cache_get "https://example.invalid/new" | jq -r .checkedAt)"
}

test_first_push_marker() {
  local repo="$TMP/firstpush" rc
  make_repo "$repo"
  in_repo "$repo" ppl_first_push_marker check
  rc=$?
  assert_eq "first push: absent at start" "1" "$rc"
  in_repo "$repo" ppl_first_push_marker set
  in_repo "$repo" ppl_first_push_marker check
  rc=$?
  assert_eq "first push: present after set" "0" "$rc"
  assert_eq "first push: marker file location" "yes" \
    "$([ -f "$repo/.git/embo/first-push-ok" ] && echo yes)"
}

test_once_marker_ttl_and_hashed_name() {
  local repo="$TMP/once" rc
  make_repo "$repo"
  PPL_NOW=1000
  in_repo "$repo" ppl_once_set "https://example.invalid/private-name main"
  PPL_NOW=1005
  in_repo "$repo" ppl_once_fresh "https://example.invalid/private-name main" 10
  rc=$?
  assert_eq "once: fresh within ttl" "0" "$rc"
  in_repo "$repo" ppl_once_fresh "https://example.invalid/other main" 10
  rc=$?
  assert_eq "once: other key not fresh" "1" "$rc"
  PPL_NOW=1011
  in_repo "$repo" ppl_once_fresh "https://example.invalid/private-name main" 10
  rc=$?
  assert_eq "once: stale after ttl" "1" "$rc"
  unset PPL_NOW
  assert_eq "once: file name never contains the key" "" \
    "$(ls "$repo/.git/embo/once" | grep private-name)"
}

test_allowlist_load() {
  local repo="$TMP/allow" tab
  tab="$(printf '\t')"
  make_repo "$repo"
  mkdir -p "$repo/.git/embo"
  printf '%s\n' \
    '# file check fingerprint added reason' \
    "docs/a.md${tab}home-path${tab}abc123${tab}2026-11-27${tab}example path in a doc" \
    "secret-marker/b.md${tab}private-term${tab}def456${tab}2026-11-27" \
    "docs/c.md${tab}secret-format${tab}789${tab}2026-11-27${tab}" \
    "docs/d.md${tab}hash${tab}aaa${tab}27-11-2026${tab}bad date" \
    > "$repo/.git/embo/allowlist.conf"
  in_repo "$repo" ppl_allowlist_load 2> "$TMP/stderr"
  ERR="$(cat "$TMP/stderr")"
  assert_eq "allowlist: one valid entry" "1" "${#PPL_AL_FILE[@]}"
  assert_eq "allowlist: file" "docs/a.md" "${PPL_AL_FILE[0]}"
  assert_eq "allowlist: check" "home-path" "${PPL_AL_CHECK[0]}"
  assert_eq "allowlist: fingerprint" "abc123" "${PPL_AL_FP[0]}"
  assert_eq "allowlist: reason" "example path in a doc" "${PPL_AL_REASON[0]}"
  assert_contains "allowlist: missing field reported" "line 3:" "$ERR"
  assert_contains "allowlist: empty reason reported" "line 4:" "$ERR"
  assert_contains "allowlist: bad date reported" "line 5:" "$ERR"
  assert_not_contains "allowlist: never echo entry text" "secret-marker" "$ERR"
}

test_allowlist_missing_file() {
  local repo="$TMP/allow2" rc
  make_repo "$repo"
  in_repo "$repo" ppl_allowlist_load 2> "$TMP/stderr"
  rc=$?
  assert_eq "allowlist missing: returns 0" "0" "$rc"
  assert_eq "allowlist missing: no entries" "0" "${#PPL_AL_FILE[@]}"
  assert_eq "allowlist missing: no message" "" "$(cat "$TMP/stderr")"
}

test_commit_no_policy_allows() {
  local repo="$TMP/c-nopolicy"
  make_repo "$repo"
  stage_file "$repo" app.txt "key $(fake_aws_key)"
  check_commit_in "$repo"
  assert_eq "commit, no policy: allowed" "0" "$RC"
  assert_eq "commit, no policy: no findings" "" "$OUT"
  assert_contains "commit, no policy: one-line notice" "no privacy policy" "$ERR"
}

test_commit_never_publish_prefix_and_exact() {
  local repo="$TMP/c-paths"
  make_repo "$repo"
  write_policy "$repo" "$FENCE_OPEN" 'never-publish:' '  - notes/' \
    '  - config/local.yaml' "$FENCE_CLOSE"
  stage_file "$repo" notes/a.md "hello"
  stage_file "$repo" config/local.yaml "x: 1"
  stage_file "$repo" config/other.yaml "x: 2"
  stage_file "$repo" notesx/b.md "hello"
  check_commit_in "$repo"
  assert_eq "paths: blocked" "1" "$RC"
  assert_contains "paths: prefix entry" "notes/a.md: never-publish path" "$OUT"
  assert_contains "paths: exact entry" "config/local.yaml: never-publish path" "$OUT"
  assert_not_contains "paths: sibling file not matched" "config/other.yaml" "$OUT"
  assert_not_contains "paths: prefix is a folder, not a string prefix" \
    "notesx/b.md" "$OUT"
  assert_not_contains "paths: a staged file is not also listed as tracked" \
    "already tracked" "$OUT"
}

test_commit_never_publish_already_tracked() {
  local repo="$TMP/c-tracked"
  make_repo "$repo"
  stage_file "$repo" notes/old.md "from before the policy"
  commit_all "$repo" "old note"
  write_policy "$repo" "$FENCE_OPEN" 'never-publish:' '  - notes/' "$FENCE_CLOSE"
  stage_file "$repo" readme.md "clean"
  check_commit_in "$repo"
  assert_eq "tracked: report only, not blocked" "0" "$RC"
  assert_contains "tracked: listed" \
    "notes/old.md: never-publish path, already tracked (report only)" "$OUT"
}

test_commit_worktree_folder_not_scanned() {
  local repo="$TMP/c-wt" wt
  make_repo "$repo"
  stage_file "$repo" .gitignore ".worktrees/"
  commit_all "$repo" "ignore worktrees"
  wt="$repo/.worktrees/side"
  fixture_git -C "$repo" worktree add -q -b side "$wt"
  stage_file "$wt" secret.md "zebra-codename here"
  commit_all "$wt" "side work"
  write_policy "$repo" "$FENCE_OPEN" 'never-publish:' '  - .worktrees/' \
    'private-terms:' '  - zebra-codename' "$FENCE_CLOSE"
  stage_file "$repo" readme.md "clean"
  check_commit_in "$repo"
  assert_eq "worktree folder: allowed" "0" "$RC"
  assert_not_contains "worktree folder: its files are not scanned" "secret.md" "$OUT"
  assert_not_contains "worktree folder: not listed as tracked" "already tracked" "$OUT"
}

test_commit_secret_formats_added_lines_only() {
  local repo="$TMP/c-secret"
  make_repo "$repo"
  stage_file "$repo" old.txt "line one" "old $(fake_aws_key)" "line three"
  commit_all "$repo" "existing"
  write_policy "$repo" "$FENCE_OPEN" 'visibility: private' "$FENCE_CLOSE"
  stage_file "$repo" old.txt "line one changed" "old $(fake_aws_key)" "line three"
  stage_file "$repo" new.txt "first" "second" "token $(fake_github_token)" \
    "$(fake_key_header)"
  check_commit_in "$repo"
  assert_eq "secret: blocked" "1" "$RC"
  assert_contains "secret: github token" "new.txt:3: secret-format" "$OUT"
  assert_contains "secret: private key header" "new.txt:4: secret-format" "$OUT"
  assert_not_contains "secret: unchanged old line not reported" \
    "old.txt:2" "$OUT"
  assert_not_contains "secret: never print the secret" "ghp_" "$OUT$ERR"
}

test_commit_private_terms_case_insensitive() {
  local repo="$TMP/c-terms"
  make_repo "$repo"
  write_policy "$repo" "$FENCE_OPEN" 'private-terms:' '  - zebra-codename' \
    '  - project-(alpha|beta)' "$FENCE_CLOSE"
  stage_file "$repo" f.md "intro" "Notes about ZEBRA-CODENAME" "plain" \
    "see project-beta"
  check_commit_in "$repo"
  assert_eq "terms: blocked" "1" "$RC"
  assert_contains "terms: case-insensitive hit" "f.md:2: private-term" "$OUT"
  assert_contains "terms: regex hit" "f.md:4: private-term" "$OUT"
  assert_not_contains "terms: never print the term" "ZEBRA" "$OUT$ERR"
}

test_commit_hash_report_by_default() {
  local repo="$TMP/c-hash"
  make_repo "$repo"
  write_policy "$repo" "$FENCE_OPEN" 'visibility: private' "$FENCE_CLOSE"
  stage_file "$repo" f.md "rewritten from $(fake_commit_hash)." \
    "sha256 $(fake_sha256)"
  check_commit_in "$repo"
  assert_eq "hash: report only by default" "0" "$RC"
  assert_contains "hash: reported" "f.md:1: commit-hash (report only)" "$OUT"
  assert_not_contains "hash: a 64-hex value is not a commit hash" "f.md:2" "$OUT"
}

test_commit_hash_blocks_when_policy_says() {
  local repo="$TMP/c-hash-block"
  make_repo "$repo"
  write_policy "$repo" "$FENCE_OPEN" 'commit-hashes: block' "$FENCE_CLOSE"
  stage_file "$repo" f.md "rewritten from $(fake_commit_hash)."
  check_commit_in "$repo"
  assert_eq "hash block: blocked" "1" "$RC"
  assert_contains "hash block: reported" "f.md:1: commit-hash" "$OUT"
  assert_not_contains "hash block: not report-only" "report only" "$OUT"
}

test_commit_home_paths() {
  local repo="$TMP/c-home"
  make_repo "$repo"
  write_policy "$repo" "$FENCE_OPEN" 'visibility: private' "$FENCE_CLOSE"
  stage_file "$repo" f.md "$(fake_mac_home)" "$(fake_linux_home)" \
    "$(fake_windows_home)" '/Users/<you>/project' '/home/$USER/src' \
    '$TMP/home/.local/state' 'ls /Users/.localized' 'C:\Users\.cache'
  check_commit_in "$repo"
  assert_eq "home: blocked" "1" "$RC"
  assert_contains "home: macOS" "f.md:1: home-path" "$OUT"
  assert_contains "home: Linux" "f.md:2: home-path" "$OUT"
  assert_contains "home: Windows" "f.md:3: home-path" "$OUT"
  assert_not_contains "home: placeholder <you>" "f.md:4" "$OUT"
  assert_not_contains "home: variable \$USER" "f.md:5" "$OUT"
  assert_not_contains "home: Linux dot folder" "f.md:6" "$OUT"
  assert_not_contains "home: macOS dot folder" "f.md:7" "$OUT"
  assert_not_contains "home: Windows dot folder" "f.md:8" "$OUT"
}

test_commit_author_email_mismatch_names_source() {
  local repo="$TMP/c-author"
  make_repo "$repo"
  write_policy "$repo" "$FENCE_OPEN" 'author-email: ^someone@example\.invalid$' \
    "$FENCE_CLOSE"
  stage_file "$repo" f.md "clean"
  check_commit_in "$repo"
  assert_eq "author: blocked" "1" "$RC"
  assert_contains "author: names the config source" \
    "author identity (git config user.email): author-email does not match the policy" \
    "$OUT"
  assert_not_contains "author: never print the address" "fixture@" "$OUT$ERR"
}

test_commit_author_email_env_source() {
  local repo="$TMP/c-author-env"
  make_repo "$repo"
  write_policy "$repo" "$FENCE_OPEN" 'author-email: ^fixture@example\.invalid$' \
    "$FENCE_CLOSE"
  stage_file "$repo" f.md "clean"
  export GIT_AUTHOR_EMAIL=other@example.invalid
  check_commit_in "$repo"
  unset GIT_AUTHOR_EMAIL
  assert_eq "author env: blocked" "1" "$RC"
  assert_contains "author env: names the environment variable" \
    "author identity (GIT_AUTHOR_EMAIL)" "$OUT"
}

test_commit_author_email_match_passes() {
  local repo="$TMP/c-author-ok"
  make_repo "$repo"
  write_policy "$repo" "$FENCE_OPEN" 'author-email: ^FIXTURE@example\.invalid$' \
    "$FENCE_CLOSE"
  stage_file "$repo" f.md "clean"
  check_commit_in "$repo"
  assert_eq "author ok: allowed (case-insensitive)" "0" "$RC"
  assert_eq "author ok: no findings" "" "$OUT"
}

test_commit_never_prints_matched_text_or_calls_network() {
  local repo="$TMP/c-nfr2"
  make_repo "$repo"
  write_policy "$repo" "$FENCE_OPEN" 'author-email: ^someone@example\.invalid$' \
    'never-publish:' '  - private/' 'private-terms:' '  - zebra-codename' \
    "$FENCE_CLOSE"
  stage_file "$repo" private/plan.md "zebra-codename" "$(fake_aws_key)" \
    "$(fake_mac_home)" "$(fake_commit_hash)"
  stub_network
  check_commit_in "$repo"
  unstub_network
  assert_eq "nfr-2: blocked" "1" "$RC"
  assert_not_contains "nfr-2: no term" "zebra" "$OUT$ERR"
  assert_not_contains "nfr-2: no secret" "AKIA" "$OUT$ERR"
  assert_not_contains "nfr-2: no home folder name" "alice" "$OUT$ERR"
  assert_not_contains "nfr-2: no hash" "0123456789abcdef" "$OUT$ERR"
  assert_not_contains "nfr-2: no address" "fixture@" "$OUT$ERR"
  assert_eq "nfr-2: no network command run" "no" \
    "$([ -f "$TMP/network-called" ] && echo yes || echo no)"
}

test_commit_placeholders_and_selectors_zero_findings() {
  local repo="$TMP/c-nfr3"
  make_repo "$repo"
  write_policy "$repo" "$FENCE_OPEN" 'author-email: ^fixture@example\.invalid$' \
    'commit-hashes: block' 'private-terms:' '  - zebra-codename' "$FENCE_CLOSE"
  stage_file "$repo" .env.example \
    'API_KEY=<your-api-key>' \
    'AWS_ACCESS_KEY_ID=your-access-key-id' \
    'GITHUB_TOKEN=${GITHUB_TOKEN}' \
    'DATABASE_URL=postgres://user:password@localhost:5432/app' \
    'PROJECT_DIR=/Users/<you>/project' \
    'SECRET_KEY=changeme'
  stage_file "$repo" site.css \
    '#main-content .nav > li a:hover { color: #1a2b3c; }' \
    '[data-testid="submit-button"] { display: none; }' \
    '.btn-primary:not(.disabled)::after { content: "->"; }'
  check_commit_in "$repo"
  assert_eq "nfr-3: allowed" "0" "$RC"
  assert_eq "nfr-3: zero findings" "" "$OUT"
}

# Runs ppl_check_push inside $1 with the remaining arguments.
check_push_in() {
  local here="$PWD" repo="$1"
  shift
  cd "$repo" || return
  ppl_check_push "$@" > "$TMP/stdout" 2> "$TMP/stderr"
  RC=$?
  cd "$here" || return
  OUT="$(cat "$TMP/stdout")"
  ERR="$(cat "$TMP/stderr")"
}

test_resolve_push_url() {
  local repo="$TMP/p-url" out rc
  make_repo "$repo"
  git -C "$repo" remote add plain git@example.invalid:team/app.git
  git -C "$repo" remote add split https://example.invalid/team/app.git
  git -C "$repo" remote set-url --push split git@example.invalid:team/push.git
  git -C "$repo" config url.git@example.invalid:.insteadOf short:
  git -C "$repo" remote add rewritten short:team/app.git
  out="$(in_repo "$repo" ppl_resolve_push_url plain)"
  assert_eq "url: plain remote" "git@example.invalid:team/app.git" "$out"
  out="$(in_repo "$repo" ppl_resolve_push_url split)"
  assert_eq "url: separate push URL wins" "git@example.invalid:team/push.git" "$out"
  out="$(in_repo "$repo" ppl_resolve_push_url rewritten)"
  assert_eq "url: rewrite rule applied" "git@example.invalid:team/app.git" "$out"
  out="$(in_repo "$repo" ppl_resolve_push_url https://example.invalid/raw.git)"
  assert_eq "url: a URL given as the remote is used as is" \
    "https://example.invalid/raw.git" "$out"
  in_repo "$repo" ppl_resolve_push_url nosuchremote > /dev/null 2>&1
  rc=$?
  assert_eq "url: unknown remote name fails" "1" "$rc"
}

push_policy_repo() {
  local repo="$1"
  shift
  make_repo "$repo"
  write_policy "$repo" "$FENCE_OPEN" "$@" "$FENCE_CLOSE"
}

test_push_allowed_exact_and_prefix() {
  local repo="$TMP/p-allow"
  push_policy_repo "$repo" 'allowed-remotes:' \
    '  - git@example.invalid:team/app.git' '  - https://example.invalid/team/'
  git -C "$repo" remote add origin git@example.invalid:team/app.git
  git -C "$repo" remote add mirror https://example.invalid/team/mirror.git
  stub_network
  check_push_in "$repo" --remote origin
  assert_eq "allowed: exact entry passes" "0" "$RC"
  check_push_in "$repo" --remote mirror
  assert_eq "allowed: prefix entry passes" "0" "$RC"
  unstub_network
  assert_eq "allowed: no network call for a non-GitHub host" "no" \
    "$([ -f "$TMP/network-called" ] && echo yes || echo no)"
}

test_push_refused_when_not_allowed() {
  local repo="$TMP/p-refuse"
  push_policy_repo "$repo" 'allowed-remotes:' '  - origin' \
    '  - git@example.invalid:team/app.git'
  git -C "$repo" remote add origin git@example.invalid:other/secret-name.git
  stub_network
  check_push_in "$repo" --remote origin
  unstub_network
  assert_eq "refused: blocked" "1" "$RC"
  assert_contains "refused: names the remote" \
    "remote origin: push URL is not on the allowed-remotes list" "$OUT"
  assert_not_contains "refused: never prints the URL" "secret-name" "$OUT$ERR"
}

test_push_judged_by_push_url_not_fetch_url() {
  local repo="$TMP/p-pushurl"
  push_policy_repo "$repo" 'allowed-remotes:' '  - git@example.invalid:team/app.git'
  git -C "$repo" remote add origin git@example.invalid:team/app.git
  git -C "$repo" remote set-url --push origin git@example.invalid:else/where.git
  stub_network
  check_push_in "$repo" --remote origin
  unstub_network
  assert_eq "push URL: refused although the fetch URL is allowed" "1" "$RC"
}

test_push_no_allowed_list_reports_only() {
  local repo="$TMP/p-nolist"
  push_policy_repo "$repo" 'never-publish:' '  - notes/'
  git -C "$repo" remote add origin git@example.invalid:team/app.git
  stub_network
  check_push_in "$repo" --remote origin
  unstub_network
  assert_eq "no list: allowed" "0" "$RC"
  assert_contains "no list: said so" \
    "remote origin: the policy has no allowed-remotes list (report only)" "$OUT"
}

test_push_no_policy_allows() {
  local repo="$TMP/p-nopolicy"
  make_repo "$repo"
  git -C "$repo" remote add origin git@example.invalid:team/app.git
  check_push_in "$repo" --remote origin
  assert_eq "push, no policy: allowed" "0" "$RC"
  assert_contains "push, no policy: one-line notice" "no privacy policy" "$ERR"
}

# Stub gh: answers `gh repo view <owner>/<repo> ...` from
# $TMP/gh/<owner>_<repo>.json, logs each call to $TMP/gh-calls, fails
# for an unknown repository, and sleeps when $TMP/gh/slow exists.
stub_gh() {
  mkdir -p "$TMP/ghbin" "$TMP/gh"
  rm -f "$TMP/gh"/*.json "$TMP/gh/slow" "$TMP/gh-calls"
  printf '%s\n' '#!/usr/bin/env bash' \
    "printf '%s\n' \"\$*\" >> \"$TMP/gh-calls\"" \
    "[ -f \"$TMP/gh/slow\" ] && sleep 5" \
    'slug="$3"' \
    "f=\"$TMP/gh/\${slug//\\//_}.json\"" \
    '[ -f "$f" ] || exit 1' \
    'cat "$f"' > "$TMP/ghbin/gh"
  chmod +x "$TMP/ghbin/gh"
  STUB_OLD_PATH="$PATH"
  PATH="$TMP/ghbin:$PATH"
}

gh_answer() {
  printf '%s\n' "$2" > "$TMP/gh/$1.json"
}

gh_calls() {
  if [ -f "$TMP/gh-calls" ]; then grep -c . "$TMP/gh-calls"; else echo 0; fi
}

github_push_repo() {
  local repo="$1" url="$2"
  shift 2
  push_policy_repo "$repo" 'allowed-remotes:' "  - $url" "$@"
  git -C "$repo" remote add origin "$url"
}

test_remote_state_fork_of_public_refused() {
  local repo="$TMP/rs-fork"
  github_push_repo "$repo" git@github.com:me/fork.git 'visibility: private'
  stub_gh
  gh_answer me_fork '{"isFork":true,"visibility":"PRIVATE","parent":{"name":"upstream","owner":{"login":"them"}}}'
  gh_answer them_upstream '{"visibility":"PUBLIC"}'
  check_push_in "$repo" --remote origin
  unstub_network
  assert_eq "fork of public: refused though the fork says private" "1" "$RC"
  assert_contains "fork of public: explained" \
    "remote origin: a fork of a public repository" "$OUT"
}

test_remote_state_visibility_mismatch_refused() {
  local repo="$TMP/rs-mismatch"
  github_push_repo "$repo" https://github.com/me/app.git 'visibility: private'
  stub_gh
  gh_answer me_app '{"isFork":false,"visibility":"PUBLIC","parent":null}'
  check_push_in "$repo" --remote origin
  unstub_network
  assert_eq "mismatch: refused" "1" "$RC"
  assert_contains "mismatch: explained" \
    "remote origin: visibility is public but the policy declares private" "$OUT"
}

test_remote_state_match_passes_with_one_call() {
  local repo="$TMP/rs-match"
  github_push_repo "$repo" git@github.com:me/app.git 'visibility: private'
  stub_gh
  gh_answer me_app '{"isFork":false,"visibility":"PRIVATE","parent":null}'
  check_push_in "$repo" --remote origin
  unstub_network
  assert_eq "match: allowed" "0" "$RC"
  assert_eq "match: one host call (no parent lookup)" "1" "$(gh_calls)"
  assert_contains "match: says it read the host" "read live" "$ERR"
}

test_remote_state_other_host_reports_only() {
  local repo="$TMP/rs-otherhost"
  github_push_repo "$repo" git@example.invalid:me/app.git 'visibility: private'
  stub_gh
  check_push_in "$repo" --remote origin
  unstub_network
  assert_eq "other host: allowed" "0" "$RC"
  assert_contains "other host: said so" \
    "remote origin: cannot read the visibility of this host (report only)" "$OUT"
  assert_eq "other host: no host call" "0" "$(gh_calls)"
}

test_remote_state_unreachable_uncached_refused() {
  local repo="$TMP/rs-down"
  github_push_repo "$repo" git@github.com:me/app.git 'visibility: private'
  stub_gh
  check_push_in "$repo" --remote origin
  unstub_network
  assert_eq "unreachable, uncached: refused" "1" "$RC"
  assert_contains "unreachable, uncached: explained" \
    "remote origin: could not read the visibility from the host" "$OUT"
}

test_remote_state_fresh_cache_used_without_call() {
  local repo="$TMP/rs-cache"
  github_push_repo "$repo" git@github.com:me/app.git 'visibility: private'
  in_repo "$repo" ppl_cache_put git@github.com:me/app.git private false "" 10000
  PPL_NOW=10600
  stub_gh
  check_push_in "$repo" --remote origin
  unstub_network
  unset PPL_NOW
  assert_eq "fresh cache: allowed while the host is down" "0" "$RC"
  assert_eq "fresh cache: no host call" "0" "$(gh_calls)"
  assert_contains "fresh cache: logged" "from cache" "$ERR"
}

test_remote_state_stale_cache_refused_when_down() {
  local repo="$TMP/rs-stale"
  github_push_repo "$repo" git@github.com:me/app.git 'visibility: private'
  in_repo "$repo" ppl_cache_put git@github.com:me/app.git private false "" 10000
  PPL_NOW=11000
  stub_gh
  check_push_in "$repo" --remote origin
  unstub_network
  unset PPL_NOW
  assert_eq "stale cache: refused when the host is down" "1" "$RC"
}

test_remote_state_live_result_cached() {
  local repo="$TMP/rs-store"
  github_push_repo "$repo" git@github.com:me/app.git 'visibility: private'
  PPL_NOW=20000
  stub_gh
  gh_answer me_app '{"isFork":false,"visibility":"PRIVATE","parent":null}'
  check_push_in "$repo" --remote origin
  unstub_network
  unset PPL_NOW
  assert_eq "stored: checkedAt" "20000" \
    "$(in_repo "$repo" ppl_cache_get git@github.com:me/app.git | jq -r .checkedAt)"
}

test_remote_state_slow_host_times_out() {
  local repo="$TMP/rs-slow" start elapsed
  github_push_repo "$repo" git@github.com:me/app.git 'visibility: private'
  stub_gh
  gh_answer me_app '{"isFork":false,"visibility":"PRIVATE","parent":null}'
  : > "$TMP/gh/slow"
  PPL_GH_TIMEOUT=1
  start=$SECONDS
  check_push_in "$repo" --remote origin
  elapsed=$((SECONDS - start))
  unset PPL_GH_TIMEOUT
  unstub_network
  assert_eq "slow host: refused" "1" "$RC"
  assert_eq "slow host: gave up within the limit" "yes" \
    "$([ "$elapsed" -le 3 ] && echo yes || echo "no ($elapsed s)")"
}

commit_as() {
  local repo="$1" email="$2" msg="$3"
  git -C "$repo" -c user.email="$email" -c core.hooksPath=/dev/null \
    commit -q -m "$msg"
}

short_of() {
  git -C "$1" rev-parse --short=8 "$2"
}

# A repo whose origin (non-GitHub, allowed) already has the first
# commit, which holds a private term that must never be re-reported.
range_repo() {
  local repo="$1"
  shift
  push_policy_repo "$repo" 'allowed-remotes:' \
    '  - git@example.invalid:team/app.git' "$@"
  git -C "$repo" remote add origin git@example.invalid:team/app.git
  stage_file "$repo" old.md "zebra-codename was here before the policy"
  commit_all "$repo" "already pushed"
  git -C "$repo" update-ref refs/remotes/origin/main HEAD
}

# Puts a <tool> first on PATH that dies of a bus error, as grep did under
# macOS /bin/bash 3.2 partway through a long push check.
stub_crash() {
  mkdir -p "$TMP/crash"
  printf '%s\n' '#!/usr/bin/env bash' 'kill -BUS $$' > "$TMP/crash/$1"
  chmod +x "$TMP/crash/$1"
  CRASH_OLD_PATH="$PATH"
  PATH="$TMP/crash:$PATH"
}

unstub_crash() {
  PATH="$CRASH_OLD_PATH"
  rm -rf "$TMP/crash"
}

test_push_crashing_grep_fails_loudly() {
  local repo="$TMP/r-grep-crash"
  range_repo "$repo" 'private-terms:' '  - zebra-codename'
  stage_file "$repo" x.txt "zebra-codename"
  commit_all "$repo" "work"
  stub_crash grep
  check_push_in "$repo" --remote origin --range origin/main..HEAD
  unstub_crash
  assert_eq "grep crash: check fails, not passes" "2" "$RC"
  assert_contains "grep crash: names the step" "could not run the check: secret-format" "$ERR"
}

test_push_crashing_awk_fails_loudly() {
  local repo="$TMP/r-awk-crash"
  range_repo "$repo" 'private-terms:' '  - zebra-codename'
  stage_file "$repo" x.txt "zebra-codename"
  commit_all "$repo" "work"
  stub_crash awk
  check_push_in "$repo" --remote origin --range origin/main..HEAD
  unstub_crash
  assert_eq "awk crash: check fails, not passes" "2" "$RC"
  assert_contains "awk crash: names the step" "could not read the added lines" "$ERR"
}

test_push_scan_prints_progress() {
  local repo="$TMP/r-progress" i
  range_repo "$repo"
  for i in 1 2 3 4 5; do
    stage_file "$repo" "f$i.txt" "line $i"
    commit_all "$repo" "commit $i"
  done
  PPL_PUSH_PROGRESS_EVERY=2
  check_push_in "$repo" --remote origin --range origin/main..HEAD
  PPL_PUSH_PROGRESS_EVERY=50
  assert_eq "progress: check passes" "0" "$RC"
  assert_contains "progress: first line" "scanned 2 of 5 commits" "$ERR"
  assert_contains "progress: second line" "scanned 4 of 5 commits" "$ERR"
}

test_push_range_checks_each_commit() {
  local repo="$TMP/r-each" c2
  range_repo "$repo" 'author-email: ^fixture@example\.invalid$' \
    'never-publish:' '  - notes/' 'private-terms:' '  - zebra-codename'
  stage_file "$repo" x.txt "key $(fake_aws_key)"
  stage_file "$repo" notes/a.md "private note"
  commit_as "$repo" other@example.invalid "add zebra-codename work"
  c2="$(short_of "$repo" HEAD)"
  stage_file "$repo" x.txt "clean"
  fixture_git -C "$repo" rm -q notes/a.md
  commit_all "$repo" "clean up"
  check_push_in "$repo" --remote origin --range origin/main..HEAD
  assert_eq "range: refused" "1" "$RC"
  assert_contains "range: secret in an earlier commit" \
    "x.txt:1: secret-format in commit $c2" "$OUT"
  assert_contains "range: never-publish path in an earlier commit" \
    "notes/a.md: never-publish path in commit $c2" "$OUT"
  assert_contains "range: commit message" \
    "commit $c2 message:1: private-term" "$OUT"
  assert_contains "range: commit author" \
    "commit $c2 author: author-email does not match the policy" "$OUT"
  assert_not_contains "range: commit already on the remote not scanned" \
    "old.md" "$OUT"
  assert_not_contains "range: never print the address" "other@" "$OUT$ERR"
}

test_push_range_skips_commits_on_other_remote_refs() {
  local repo="$TMP/r-base" c3
  range_repo "$repo" 'author-email: ^fixture@example\.invalid$'
  git -C "$repo" update-ref refs/remotes/origin/feature HEAD
  stage_file "$repo" dev.txt "base branch work"
  commit_as "$repo" other@example.invalid "work merged on the base branch"
  git -C "$repo" update-ref refs/remotes/origin/dev HEAD
  check_push_in "$repo" --remote origin --range origin/feature..HEAD
  assert_eq "range: commits already on another remote ref pass" "0" "$RC"
  stage_file "$repo" mine.txt "new work"
  commit_as "$repo" other@example.invalid "unpublished work"
  c3="$(short_of "$repo" HEAD)"
  check_push_in "$repo" --remote origin --range origin/feature..HEAD
  assert_eq "range: unpublished commit by that author refused" "1" "$RC"
  assert_contains "range: unpublished commit named" \
    "commit $c3 author: author-email does not match the policy" "$OUT"
  assert_not_contains "range: base-branch commit not scanned" \
    "commit $(short_of "$repo" origin/dev) author" "$OUT"
}

test_push_new_ref_scans_only_unpushed_commits() {
  local repo="$TMP/r-new" c2
  range_repo "$repo" 'private-terms:' '  - zebra-codename'
  stage_file "$repo" y.md "more zebra-codename"
  commit_all "$repo" "new work"
  c2="$(short_of "$repo" HEAD)"
  check_push_in "$repo" --remote origin --new HEAD
  assert_eq "new ref: refused" "1" "$RC"
  assert_contains "new ref: unpushed commit scanned" \
    "y.md:1: private-term in commit $c2" "$OUT"
  assert_not_contains "new ref: pushed commit not scanned" "old.md" "$OUT"
}

test_push_new_ref_without_remote_refs_scans_all() {
  local repo="$TMP/r-first"
  range_repo "$repo" 'private-terms:' '  - zebra-codename'
  git -C "$repo" update-ref -d refs/remotes/origin/main
  check_push_in "$repo" --remote origin --new HEAD
  assert_eq "first push: refused" "1" "$RC"
  assert_contains "first push: every commit scanned" "old.md:1: private-term" "$OUT"
}

test_push_tag_range_covered() {
  local repo="$TMP/r-tag" c2
  range_repo "$repo" 'private-terms:' '  - zebra-codename'
  stage_file "$repo" z.md "tagged zebra-codename"
  commit_all "$repo" "release work"
  c2="$(short_of "$repo" HEAD)"
  fixture_git -C "$repo" tag -a v1 -m "v1"
  check_push_in "$repo" --remote origin --range origin/main..v1
  assert_eq "tag: refused" "1" "$RC"
  assert_contains "tag: tagged commit scanned" \
    "z.md:1: private-term in commit $c2" "$OUT"
}

test_push_message_text_and_file_checked() {
  local repo="$TMP/r-msg"
  range_repo "$repo" 'private-terms:' '  - zebra-codename'
  printf '%s\n' "PR body" "token $(fake_github_token)" > "$TMP/body.md"
  check_push_in "$repo" --remote origin \
    --message "Release the zebra-codename build" --message-file "$TMP/body.md"
  assert_eq "message: refused" "1" "$RC"
  assert_contains "message: text" "message:1: private-term" "$OUT"
  assert_contains "message: file" "message:2: secret-format" "$OUT"
  assert_not_contains "message: never print the text" "zebra" "$OUT$ERR"
}

test_once_marker_skips_second_check_of_same_push() {
  local repo="$TMP/o-skip"
  github_push_repo "$repo" git@github.com:me/app.git 'visibility: private'
  git -C "$repo" update-ref refs/remotes/origin/main HEAD
  stage_file "$repo" a.md "clean"
  commit_all "$repo" "work"
  stub_gh
  gh_answer me_app '{"isFork":false,"visibility":"PRIVATE","parent":null}'
  PPL_NOW=30000
  check_push_in "$repo" --remote origin --new HEAD
  assert_eq "once: first check passes" "0" "$RC"
  rm -f "$repo/.git/embo/remote-cache.json"
  PPL_NOW=30003
  check_push_in "$repo" --remote origin --range origin/main..HEAD
  assert_eq "once: second layer passes" "0" "$RC"
  assert_contains "once: second layer says why" "already checked" "$ERR"
  assert_eq "once: no second host call" "1" "$(gh_calls)"
  PPL_NOW=30030
  check_push_in "$repo" --remote origin --new HEAD
  assert_eq "once: marker expired, host asked again" "2" "$(gh_calls)"
  unset PPL_NOW
  unstub_network
}

test_once_marker_never_records_a_refusal() {
  local repo="$TMP/o-deny"
  range_repo "$repo" 'private-terms:' '  - zebra-codename'
  stage_file "$repo" b.md "zebra-codename"
  commit_all "$repo" "work"
  check_push_in "$repo" --remote origin --range origin/main..HEAD
  assert_eq "once deny: first refused" "1" "$RC"
  check_push_in "$repo" --remote origin --range origin/main..HEAD
  assert_eq "once deny: second still refused" "1" "$RC"
  assert_not_contains "once deny: not skipped" "already checked" "$ERR"
}

test_passed_push_sets_first_push_marker() {
  local repo="$TMP/o-first" rc
  range_repo "$repo"
  in_repo "$repo" ppl_first_push_marker check
  rc=$?
  assert_eq "first-push marker: absent before" "1" "$rc"
  check_push_in "$repo" --remote origin --range origin/main..HEAD
  in_repo "$repo" ppl_first_push_marker check
  rc=$?
  assert_eq "first-push marker: set by a passed push" "0" "$rc"
}

# NFR-1: commit check median under 1 s, never over 2 s, on a staged diff
# in a repository of several thousand files. Prints the measurement.
test_commit_check_performance() {
  local repo="$TMP/perf" i j t ms sorted median max TIMEFORMAT=%R
  local times=()
  make_repo "$repo"
  mkdir -p "$repo/src"
  for i in $(seq 1 3000); do
    printf 'line one of %s\nline two\n' "$i" > "$repo/src/f$i.txt"
  done
  fixture_git -C "$repo" add -A
  commit_all "$repo" "3000 files"
  write_policy "$repo" "$FENCE_OPEN" 'author-email: ^fixture@example\.invalid$' \
    'never-publish:' '  - notes/' '  - config/local.yaml' '  - private/' \
    'private-terms:' '  - zebra-codename' '  - project-(alpha|beta)' \
    '  - internal-[0-9]+' "$FENCE_CLOSE"
  for i in $(seq 1 20); do
    for j in $(seq 1 50); do
      printf 'added line %s of file %s with some ordinary text\n' "$j" "$i"
    done >> "$repo/src/f$i.txt"
  done
  fixture_git -C "$repo" add -A
  for i in 1 2 3 4 5 6 7; do
    { time in_repo "$repo" ppl_check_commit > /dev/null 2>&1; } 2> "$TMP/time"
    t="$(cat "$TMP/time")"
    ms="${t/./}"
    times[${#times[@]}]=$((10#$ms))
  done
  sorted="$(printf '%s\n' "${times[@]}" | sort -n)"
  median="$(printf '%s\n' "$sorted" | sed -n 4p)"
  max="$(printf '%s\n' "$sorted" | sed -n 7p)"
  printf 'perf: commit check on 3000 files, 1000 added lines: median %s ms, max %s ms\n' \
    "$median" "$max"
  assert_eq "perf: median under 1 s" "yes" "$([ "$median" -lt 1000 ] && echo yes || echo "no ($median ms)")"
  assert_eq "perf: max at most 2 s" "yes" "$([ "$max" -le 2000 ] && echo yes || echo "no ($max ms)")"
}

tab() { printf '\t'; }

# allow_entry <repo> <file> <check> <line-content> <date> <reason>
allow_entry() {
  mkdir -p "$1/.git/embo"
  printf '%s\t%s\t%s\t%s\t%s\n' "$2" "$3" "$(ppl__hash "$4")" "$5" "$6" \
    >> "$1/.git/embo/allowlist.conf"
}

test_allowlist_check_exact_match() {
  local repo="$TMP/al-match" rc
  make_repo "$repo"
  allow_entry "$repo" docs/a.md home-path "see the example path" 2026-11-27 "doc example"
  in_repo "$repo" ppl_allowlist_load
  in_repo "$repo" ppl_allowlist_check docs/a.md home-path "$(ppl__hash "see the example path")" 2> /dev/null
  rc=$?
  assert_eq "allow check: exact match" "0" "$rc"
  in_repo "$repo" ppl_allowlist_check docs/a.md private-term "$(ppl__hash "see the example path")"
  rc=$?
  assert_eq "allow check: other check" "1" "$rc"
  in_repo "$repo" ppl_allowlist_check docs/b.md home-path "$(ppl__hash "see the example path")"
  rc=$?
  assert_eq "allow check: other file" "1" "$rc"
  in_repo "$repo" ppl_allowlist_check docs/a.md home-path "$(ppl__hash "another line")"
  rc=$?
  assert_eq "allow check: other line content" "1" "$rc"
}

test_allowlist_cap_names_oldest_unused() {
  local repo="$TMP/al-cap" i
  make_repo "$repo"
  allow_entry "$repo" a/oldest.md private-term "used line" 2020-01-01 "used"
  allow_entry "$repo" a/second.md private-term "never used" 2020-01-02 "unused"
  for i in $(seq 1 49); do
    allow_entry "$repo" "b/f$i.md" private-term "line $i" 2026-11-27 "bulk"
  done
  printf '2026-11-27\ta/oldest.md\tprivate-term\t%s\n' "$(ppl__hash "used line")" \
    > "$repo/.git/embo/allowlist.log"
  in_repo "$repo" ppl_allowlist_load 2> "$TMP/stderr"
  ERR="$(cat "$TMP/stderr")"
  assert_eq "cap: all entries still active" "51" "${#PPL_AL_FILE[@]}"
  assert_contains "cap: reported" "51 entries, over the cap of 50" "$ERR"
  assert_contains "cap: oldest unused named by line" "line 2 is the oldest unused" "$ERR"
}

test_allowlisted_finding_suppressed_and_logged() {
  local repo="$TMP/al-commit"
  make_repo "$repo"
  write_policy "$repo" "$FENCE_OPEN" 'private-terms:' '  - zebra-codename' "$FENCE_CLOSE"
  allow_entry "$repo" f.md private-term "a reviewed zebra-codename mention" 2026-11-27 \
    "public name since the launch"
  stage_file "$repo" f.md "new intro" "more" "a reviewed zebra-codename mention"
  stage_file "$repo" g.md "a reviewed zebra-codename mention"
  check_commit_in "$repo"
  assert_eq "allow commit: still blocked by the unlisted copy" "1" "$RC"
  assert_not_contains "allow commit: listed finding suppressed" "f.md:" "$OUT"
  assert_contains "allow commit: identical line elsewhere reported" \
    "g.md:1: private-term" "$OUT"
  assert_contains "allow commit: suppression noted" "allow-list" "$ERR"
  assert_eq "allow commit: suppression logged" "1" \
    "$(grep -c 'f.md' "$repo/.git/embo/allowlist.log")"
}

gitignore_repo() {
  local repo="$1"
  shift
  make_repo "$repo"
  write_policy "$repo" "$FENCE_OPEN" "$@" "$FENCE_CLOSE"
  printf '%s\n' '# build output' 'notes/' 'build/' '/zebra-codename-drafts/' '*.log' \
    > "$repo/.gitignore"
}

test_gitignore_entries_reported_by_line() {
  local repo="$TMP/gi-report"
  gitignore_repo "$repo" 'never-publish:' '  - notes/' 'private-terms:' '  - zebra-codename'
  stage_file "$repo" readme.md "clean"
  check_commit_in "$repo"
  assert_eq "gitignore: report only" "0" "$RC"
  assert_contains "gitignore: never-publish entry" \
    ".gitignore:2: ignore entry names private structure (report only)" "$OUT"
  assert_contains "gitignore: private-term entry" \
    ".gitignore:4: ignore entry names private structure (report only)" "$OUT"
  assert_not_contains "gitignore: ordinary entry" ".gitignore:3" "$OUT"
  assert_not_contains "gitignore: glob entry" ".gitignore:5" "$OUT"
  assert_not_contains "gitignore: never echo the entry" "zebra" "$OUT$ERR"
}

test_gitignore_fix_moves_entries_and_covers_them() {
  local repo="$TMP/gi-fix" exclude
  gitignore_repo "$repo" 'never-publish:' '  - notes/' 'private-terms:' '  - zebra-codename'
  in_repo "$repo" ppl_read_policy
  in_repo "$repo" ppl_check_gitignore --fix > /dev/null 2> "$TMP/stderr"
  exclude="$repo/.git/info/exclude"
  assert_eq "fix: .gitignore keeps ordinary entries" \
    "# build output|build/|*.log" "$(paste -sd'|' "$repo/.gitignore")"
  assert_eq "fix: never-publish entry moved to exclude" "1" "$(grep -c '^notes/$' "$exclude")"
  assert_eq "fix: private-term entry moved to exclude" "1" \
    "$(grep -c '^/zebra-codename-drafts/$' "$exclude")"
  in_repo "$repo" ppl_read_policy
  assert_eq "fix: moved entry now covered by never-publish" \
    "zebra-codename-drafts/|notes/" "$(IFS='|'; printf '%s' "${PPL_NEVER_PUBLISH[*]}")"
  assert_contains "fix: tells the user to commit the change" "commit" "$(cat "$TMP/stderr")"
  stage_file "$repo" readme.md "clean"
  check_commit_in "$repo"
  assert_not_contains "fix: nothing left to report" ".gitignore" "$OUT"
}

test_gitignore_fix_adds_never_publish_key() {
  local repo="$TMP/gi-nokey"
  gitignore_repo "$repo" 'private-terms:' '  - zebra-codename'
  in_repo "$repo" ppl_read_policy
  in_repo "$repo" ppl_check_gitignore --fix > /dev/null 2>&1
  in_repo "$repo" ppl_read_policy 2> "$TMP/stderr"
  assert_eq "no key: policy still parses cleanly" "" "$(cat "$TMP/stderr")"
  assert_eq "no key: entry added under a new never-publish key" \
    "zebra-codename-drafts/" "${PPL_NEVER_PUBLISH[*]:-}"
}

# hook_repo <repo> [policy lines...] — a repo with the embo hooks
# installed in its own hooks folder; no policy when no lines are given.
hook_repo() {
  local repo="$1"
  shift
  make_repo "$repo"
  git -C "$repo" config core.hooksPath "$repo/.git/hooks"
  [ $# -gt 0 ] && write_policy "$repo" "$FENCE_OPEN" "$@" "$FENCE_CLOSE"
  in_repo "$repo" ppl_install_hooks > /dev/null 2>&1
}

# Commits with hooks enabled; sets RC and ERR.
hooked_commit() {
  git -C "$1" commit -q -m "$2" > /dev/null 2> "$TMP/stderr"
  RC=$?
  ERR="$(cat "$TMP/stderr")"
}

# Pushes with hooks enabled; sets RC and ERR.
hooked_push() {
  local repo="$1"
  shift
  git -C "$repo" push -q "$@" > /dev/null 2> "$TMP/stderr"
  RC=$?
  ERR="$(cat "$TMP/stderr")"
}

commit_count() {
  git -C "$1" rev-list --count HEAD
}

test_install_copies_hooks_and_library() {
  local repo="$TMP/h-install" h
  hook_repo "$repo" 'visibility: private'
  for h in pre-commit pre-push embo-privacy-policy-lib.sh; do
    assert_eq "install: $h present" "yes" \
      "$([ -f "$repo/.git/hooks/$h" ] && echo yes || echo no)"
  done
  assert_eq "install: pre-commit executable" "yes" \
    "$([ -x "$repo/.git/hooks/pre-commit" ] && echo yes || echo no)"
}

test_install_refuses_hooks_path_outside_git_folder() {
  local repo="$TMP/h-husky" rc
  make_repo "$repo"
  git -C "$repo" config core.hooksPath .husky
  in_repo "$repo" ppl_install_hooks > /dev/null 2> "$TMP/stderr"
  rc=$?
  assert_eq "husky: refused" "2" "$rc"
  assert_contains "husky: explained" "outside this repository's git folder" "$(cat "$TMP/stderr")"
  assert_eq "husky: nothing written" "no" "$([ -e "$repo/.husky" ] && echo yes || echo no)"
}

test_precommit_refuses_a_finding() {
  local repo="$TMP/h-refuse"
  hook_repo "$repo" 'private-terms:' '  - zebra-codename'
  stage_file "$repo" f.md "zebra-codename"
  hooked_commit "$repo" "add"
  assert_eq "pre-commit: refused" "yes" "$([ "$RC" -ne 0 ] && echo yes || echo no)"
  assert_contains "pre-commit: shows the finding" "f.md:1: private-term" "$ERR"
  assert_eq "pre-commit: no commit made" "1" "$(commit_count "$repo")"
}

test_precommit_allows_clean_and_no_policy() {
  local repo="$TMP/h-clean" bare="$TMP/h-nopolicy"
  hook_repo "$repo" 'private-terms:' '  - zebra-codename'
  stage_file "$repo" f.md "ordinary text"
  hooked_commit "$repo" "add"
  assert_eq "pre-commit: clean commit allowed" "0" "$RC"
  hook_repo "$bare"
  stage_file "$bare" f.md "anything"
  hooked_commit "$bare" "add"
  assert_eq "pre-commit: no policy allowed" "0" "$RC"
}

test_precommit_chains_existing_hook() {
  local repo="$TMP/h-chain"
  make_repo "$repo"
  git -C "$repo" config core.hooksPath "$repo/.git/hooks"
  mkdir -p "$repo/.git/hooks"
  printf '%s\n' '#!/usr/bin/env bash' ": > \"$TMP/chained-ran\"" 'exit 0' \
    > "$repo/.git/hooks/pre-commit"
  chmod +x "$repo/.git/hooks/pre-commit"
  write_policy "$repo" "$FENCE_OPEN" 'visibility: private' "$FENCE_CLOSE"
  in_repo "$repo" ppl_install_hooks > /dev/null 2>&1
  assert_eq "chain: existing hook kept" "yes" \
    "$([ -x "$repo/.git/hooks/pre-commit.before-embo" ] && echo yes || echo no)"
  rm -f "$TMP/chained-ran"
  stage_file "$repo" f.md "clean"
  hooked_commit "$repo" "add"
  assert_eq "chain: commit allowed" "0" "$RC"
  assert_eq "chain: existing hook ran" "yes" \
    "$([ -f "$TMP/chained-ran" ] && echo yes || echo no)"
  printf '%s\n' '#!/usr/bin/env bash' 'exit 3' > "$repo/.git/hooks/pre-commit.before-embo"
  stage_file "$repo" g.md "clean"
  hooked_commit "$repo" "add more"
  assert_eq "chain: existing hook failure stops the commit" "yes" \
    "$([ "$RC" -ne 0 ] && echo yes || echo no)"
}

test_precommit_fails_closed() {
  local repo="$TMP/h-closed"
  hook_repo "$repo" 'visibility: private'
  printf '%s\n' 'ppl_check_commit() { return 2; }' >> "$repo/.git/hooks/embo-privacy-policy-lib.sh"
  stage_file "$repo" f.md "clean"
  hooked_commit "$repo" "add"
  assert_eq "closed: internal error refuses" "yes" "$([ "$RC" -ne 0 ] && echo yes || echo no)"
  assert_contains "closed: says so" "failed internally" "$ERR"
  rm -f "$repo/.git/hooks/embo-privacy-policy-lib.sh"
  hooked_commit "$repo" "add"
  assert_eq "closed: missing library refuses" "yes" "$([ "$RC" -ne 0 ] && echo yes || echo no)"
  assert_contains "closed: names the fix" "/embo:init" "$ERR"
}

# push_repo <name> — a hooked repo whose clean main is already on a
# local bare remote that the policy allows; the private term is
# "zebra-codename".
push_repo() {
  local repo="$TMP/$1" bare="$TMP/$1-remote.git"
  hook_repo "$repo"
  git init -q --bare "$bare"
  git -C "$repo" remote add origin "$bare"
  git -C "$repo" push -q origin HEAD:refs/heads/main 2> /dev/null
  git -C "$repo" fetch -q origin
  write_policy "$repo" "$FENCE_OPEN" 'allowed-remotes:' "  - $bare" \
    'private-terms:' '  - zebra-codename' "$FENCE_CLOSE"
  PUSH_REPO="$repo"
  PUSH_BARE="$bare"
}

test_prepush_allows_clean_push() {
  push_repo pp-clean
  stage_file "$PUSH_REPO" a.md "ordinary"
  commit_all "$PUSH_REPO" "work"
  hooked_push "$PUSH_REPO" origin HEAD:refs/heads/main
  assert_eq "pre-push: clean push allowed" "0" "$RC"
}

test_prepush_refuses_term_in_an_earlier_commit() {
  local before
  push_repo pp-term
  before="$(git -C "$PUSH_BARE" rev-parse main)"
  stage_file "$PUSH_REPO" a.md "zebra-codename"
  commit_all "$PUSH_REPO" "add"
  stage_file "$PUSH_REPO" a.md "clean again"
  commit_all "$PUSH_REPO" "remove"
  hooked_push "$PUSH_REPO" origin HEAD:refs/heads/main
  assert_eq "pre-push: refused" "yes" "$([ "$RC" -ne 0 ] && echo yes || echo no)"
  assert_contains "pre-push: shows the finding" "a.md:1: private-term in commit" "$ERR"
  assert_eq "pre-push: remote unchanged" "$before" "$(git -C "$PUSH_BARE" rev-parse main)"
}

test_prepush_refuses_disallowed_remote() {
  local other="$TMP/pp-other.git"
  push_repo pp-remote
  git init -q --bare "$other"
  git -C "$PUSH_REPO" remote add other "$other"
  hooked_push "$PUSH_REPO" other HEAD:refs/heads/main
  assert_eq "pre-push: disallowed remote refused" "yes" "$([ "$RC" -ne 0 ] && echo yes || echo no)"
  assert_contains "pre-push: names the remote" \
    "remote other: push URL is not on the allowed-remotes list" "$ERR"
}

test_prepush_new_branch_scans_only_new_commits() {
  push_repo pp-new
  rm -f "$PUSH_REPO/.git/embo/privacy-policy.conf"
  stage_file "$PUSH_REPO" old.md "zebra-codename before the policy"
  commit_all "$PUSH_REPO" "old"
  hooked_push "$PUSH_REPO" origin HEAD:refs/heads/main
  write_policy "$PUSH_REPO" "$FENCE_OPEN" 'allowed-remotes:' "  - $PUSH_BARE" \
    'private-terms:' '  - zebra-codename' "$FENCE_CLOSE"
  git -C "$PUSH_REPO" checkout -q -b feat
  stage_file "$PUSH_REPO" new.md "clean"
  commit_all "$PUSH_REPO" "new"
  hooked_push "$PUSH_REPO" origin feat
  assert_eq "pre-push: new branch with only clean new commits allowed" "0" "$RC"
}

test_prepush_delete_checks_remote_not_content() {
  push_repo pp-delete
  rm -f "$PUSH_REPO/.git/embo/privacy-policy.conf"
  git -C "$PUSH_REPO" checkout -q -b side
  stage_file "$PUSH_REPO" s.md "zebra-codename"
  commit_all "$PUSH_REPO" "side"
  hooked_push "$PUSH_REPO" origin side
  write_policy "$PUSH_REPO" "$FENCE_OPEN" 'allowed-remotes:' "  - $PUSH_BARE" \
    'private-terms:' '  - zebra-codename' "$FENCE_CLOSE"
  hooked_push "$PUSH_REPO" origin :side
  assert_eq "pre-push: delete allowed without a content scan" "0" "$RC"
}

test_prepush_refuses_tag_on_private_commit() {
  push_repo pp-tag
  stage_file "$PUSH_REPO" t.md "zebra-codename"
  commit_all "$PUSH_REPO" "tagged"
  fixture_git -C "$PUSH_REPO" tag -a v1 -m v1
  hooked_push "$PUSH_REPO" origin v1
  assert_eq "pre-push: tag refused" "yes" "$([ "$RC" -ne 0 ] && echo yes || echo no)"
  assert_contains "pre-push: tag content found" "t.md:1: private-term" "$ERR"
}

test_prepush_runs_from_linked_worktree() {
  local wt
  push_repo pp-wt
  wt="$TMP/pp-wt-linked"
  fixture_git -C "$PUSH_REPO" worktree add -q -b wtbranch "$wt"
  stage_file "$wt" w.md "zebra-codename"
  commit_all "$wt" "from the worktree"
  hooked_push "$wt" origin wtbranch
  assert_eq "worktree: push refused by the shared hook" "yes" \
    "$([ "$RC" -ne 0 ] && echo yes || echo no)"
  assert_contains "worktree: finding shown" "w.md:1: private-term" "$ERR"
}

# Runs ppl_hook_state inside $1; sets RC and OUT.
hook_state_in() {
  OUT="$(in_repo "$1" ppl_hook_state 2> /dev/null)"
  RC=$?
}

test_hook_state_reports_each_case() {
  local repo="$TMP/hs" lib
  make_repo "$repo"
  git -C "$repo" config core.hooksPath "$repo/.git/hooks"
  hook_state_in "$repo"
  assert_eq "state: missing before install" "missing" "$OUT"
  assert_eq "state: missing is a failure" "1" "$RC"
  in_repo "$repo" ppl_install_hooks > /dev/null 2>&1
  hook_state_in "$repo"
  assert_eq "state: installed" "installed" "$OUT"
  assert_eq "state: installed succeeds" "0" "$RC"
  printf '%s\n' '# edited' >> "$repo/.git/hooks/pre-push"
  hook_state_in "$repo"
  assert_eq "state: an edited hook is changed" "changed" "$OUT"
  in_repo "$repo" ppl_install_hooks > /dev/null 2>&1
  lib="$repo/.git/hooks/embo-privacy-policy-lib.sh"
  printf '%s\n' '# older copy' >> "$lib"
  hook_state_in "$repo"
  assert_eq "state: an outdated library copy is changed" "changed" "$OUT"
}

test_hook_state_follows_hooks_path() {
  local repo="$TMP/hs-path"
  hook_repo "$repo"
  git -C "$repo" config core.hooksPath "$repo/.git/other-hooks"
  hook_state_in "$repo"
  assert_eq "state: hooks path moved inside the git folder" "missing" "$OUT"
  git -C "$repo" config core.hooksPath .husky
  hook_state_in "$repo"
  assert_eq "state: hooks path in the working tree" "outside" "$OUT"
  assert_eq "state: outside is a failure" "1" "$RC"
}

test_hook_state_outside_a_repo() {
  local dir="$TMP/hs-norepo"
  mkdir -p "$dir"
  hook_state_in "$dir"
  assert_eq "state: no repository" "no-repo" "$OUT"
}

WRAPPER="$HERE/../bin/embo-privacy"

test_wrapper_runs_library_entry_points() {
  local repo="$TMP/wrap" out rc
  make_repo "$repo"
  git -C "$repo" config core.hooksPath "$repo/.git/hooks"
  out="$(cd "$repo" && "$WRAPPER" hook-state)"
  assert_eq "wrapper: hook-state before install" "missing" "$out"
  (cd "$repo" && "$WRAPPER" install-hooks > /dev/null 2>&1)
  out="$(cd "$repo" && "$WRAPPER" hook-state)"
  assert_eq "wrapper: install-hooks then hook-state" "installed" "$out"
  write_policy "$repo" "$FENCE_OPEN" 'private-terms:' '  - zebra-codename' "$FENCE_CLOSE"
  stage_file "$repo" f.md "zebra-codename"
  out="$(cd "$repo" && "$WRAPPER" check-commit 2> /dev/null)"
  rc=$?
  assert_eq "wrapper: check-commit refuses" "1" "$rc"
  assert_contains "wrapper: check-commit finding" "f.md:1: private-term" "$out"
  (cd "$repo" && "$WRAPPER" no-such-mode > /dev/null 2>&1)
  rc=$?
  assert_eq "wrapper: unknown mode is an error" "2" "$rc"
  out="$(cd "$TMP" && "$WRAPPER" -C "$repo" hook-state)"
  assert_eq "wrapper: -C runs in the named repository" "installed" "$out"
  (cd "$TMP" && "$WRAPPER" -C "$TMP/no-such-dir" hook-state > /dev/null 2>&1)
  rc=$?
  assert_eq "wrapper: -C to a missing folder is an error" "2" "$rc"
}

# Runs ppl_report_repo_start inside $1; sets RC, OUT, ERR.
report_in() {
  local here="$PWD"
  cd "$1" || return
  ppl_report_repo_start > "$TMP/stdout" 2> "$TMP/stderr"
  RC=$?
  cd "$here" || return
  OUT="$(cat "$TMP/stdout")"
  ERR="$(cat "$TMP/stderr")"
}

test_report_no_policy_one_line() {
  local repo="$TMP/rep-none"
  make_repo "$repo"
  git -C "$repo" remote add origin git@github.com:me/app.git
  stub_gh
  gh_answer me_app '{"isFork":false,"visibility":"PUBLIC","parent":null}'
  report_in "$repo"
  unstub_network
  assert_eq "report, no policy: succeeds" "0" "$RC"
  assert_eq "report, no policy: one line" "1" "$(printf '%s\n' "$OUT" | grep -c .)"
  assert_contains "report, no policy: says so" "no privacy policy" "$OUT"
  assert_contains "report, no policy: still reads the remote" "remote origin is public" "$OUT"
  assert_eq "report, no policy: writes no policy" "no" \
    "$([ -f "$repo/.git/embo/privacy-policy.conf" ] && echo yes || echo no)"
}

test_report_fork_of_public_flagged() {
  local repo="$TMP/rep-fork"
  make_repo "$repo"
  write_policy "$repo" "$FENCE_OPEN" 'visibility: private' "$FENCE_CLOSE"
  git -C "$repo" remote add origin git@github.com:me/fork.git
  stub_gh
  gh_answer me_fork '{"isFork":true,"visibility":"PRIVATE","parent":{"name":"up","owner":{"login":"them"}}}'
  gh_answer them_up '{"visibility":"PUBLIC"}'
  report_in "$repo"
  unstub_network
  assert_contains "report, fork: policy present" "privacy policy present" "$OUT"
  assert_contains "report, fork: flagged" \
    "a fork of a public repository, so it cannot become private" "$OUT"
  assert_contains "report, fork: hook state" "hooks: missing" "$OUT"
}

test_report_other_host_and_no_remote() {
  local repo="$TMP/rep-other" bare="$TMP/rep-noremote"
  make_repo "$repo"
  git -C "$repo" remote add origin git@example.invalid:me/app.git
  stub_gh
  report_in "$repo"
  assert_contains "report, other host: visibility unknown" \
    "remote origin: visibility unknown (not GitHub)" "$OUT"
  make_repo "$bare"
  report_in "$bare"
  unstub_network
  assert_contains "report, no remote: said so" "no remote yet" "$OUT"
}

test_first_push_reports_missing_hooks() {
  local repo="$TMP/fp-hooks"
  range_repo "$repo"
  git -C "$repo" config core.hooksPath "$repo/.git/hooks"
  check_push_in "$repo" --remote origin --range origin/main..HEAD
  assert_eq "first push: not refused" "0" "$RC"
  assert_contains "first push: hooks reported" \
    "first push from this repository while the privacy hooks are missing (report only)" "$OUT"
  check_push_in "$repo" --remote origin --range origin/main..HEAD
  assert_not_contains "later push: not repeated" "first push" "$OUT"
}

# Runs ppl_scan_history inside $1 with the remaining arguments.
scan_in() {
  local here="$PWD" repo="$1"
  shift
  cd "$repo" || return
  ppl_scan_history "$@" > "$TMP/stdout" 2> "$TMP/stderr"
  RC=$?
  cd "$here" || return
  OUT="$(cat "$TMP/stdout")"
  ERR="$(cat "$TMP/stderr")"
}

# History: c1 adds a secret and a never-publish file, c2 removes both,
# c3 is clean. Sets C1 (full hash) and C2.
history_repo() {
  local repo="$1"
  shift
  make_repo "$repo"
  [ $# -gt 0 ] && write_policy "$repo" "$FENCE_OPEN" "$@" "$FENCE_CLOSE"
  stage_file "$repo" x.txt "key $(fake_aws_key)"
  stage_file "$repo" notes/plan.md "draft"
  commit_all "$repo" "c1"
  C1="$(git -C "$repo" rev-parse HEAD)"
  stage_file "$repo" x.txt "clean"
  fixture_git -C "$repo" rm -q notes/plan.md
  commit_all "$repo" "c2"
  C2="$(git -C "$repo" rev-parse HEAD)"
  stage_file "$repo" y.txt "clean too"
  commit_all "$repo" "c3"
}

test_scan_finds_old_leaks_with_full_hashes() {
  local repo="$TMP/scan-all"
  history_repo "$repo" 'never-publish:' '  - notes/'
  scan_in "$repo"
  assert_eq "scan: findings make it fail" "1" "$RC"
  assert_contains "scan: secret with full hash" "x.txt:1: secret-format in commit $C1" "$OUT"
  assert_contains "scan: never-publish path with full hash" \
    "notes/plan.md: never-publish path in commit $C1" "$OUT"
  assert_contains "scan: summary separates commits with findings from commits scanned" \
    "2 findings in 1 of 4 commits scanned" "$OUT"
  assert_contains "scan: names the purge route" "support" "$OUT"
  assert_not_contains "scan: never the matched text" "AKIA" "$OUT$ERR"
  assert_eq "scan: writes nothing tracked" "" "$(git -C "$repo" status --porcelain)"
}

test_scan_range_limits_the_walk() {
  local repo="$TMP/scan-range"
  history_repo "$repo" 'never-publish:' '  - notes/'
  scan_in "$repo" "$C2..HEAD"
  assert_eq "scan range: nothing after the fix" "0" "$RC"
  assert_contains "scan range: summary" "0 findings" "$OUT"
}

test_scan_without_policy_checks_formats() {
  local repo="$TMP/scan-nopolicy"
  history_repo "$repo"
  scan_in "$repo"
  assert_eq "scan, no policy: still finds the secret" "1" "$RC"
  assert_contains "scan, no policy: secret found" "x.txt:1: secret-format in commit $C1" "$OUT"
  assert_contains "scan, no policy: says what it checked" \
    "secret formats and home paths only" "$ERR"
}

test_scan_reports_progress() {
  local repo="$TMP/scan-progress" i
  make_repo "$repo"
  for i in $(seq 1 11); do
    fixture_git -C "$repo" commit -q --allow-empty -m "c$i"
  done
  PPL_SCAN_PROGRESS_EVERY=5
  scan_in "$repo"
  PPL_SCAN_PROGRESS_EVERY=200
  assert_contains "scan: progress line" "scanned 5 of 12 commits" "$ERR"
  assert_contains "scan: next progress line" "scanned 10 of 12 commits" "$ERR"
}

TESTS=(
  test_push_crashing_grep_fails_loudly
  test_push_crashing_awk_fails_loudly
  test_push_scan_prints_progress
  test_scan_finds_old_leaks_with_full_hashes
  test_scan_range_limits_the_walk
  test_scan_without_policy_checks_formats
  test_scan_reports_progress
  test_report_no_policy_one_line
  test_report_fork_of_public_flagged
  test_report_other_host_and_no_remote
  test_first_push_reports_missing_hooks
  test_wrapper_runs_library_entry_points
  test_hook_state_reports_each_case
  test_hook_state_follows_hooks_path
  test_hook_state_outside_a_repo
  test_install_copies_hooks_and_library
  test_install_refuses_hooks_path_outside_git_folder
  test_precommit_refuses_a_finding
  test_precommit_allows_clean_and_no_policy
  test_precommit_chains_existing_hook
  test_precommit_fails_closed
  test_prepush_allows_clean_push
  test_prepush_refuses_term_in_an_earlier_commit
  test_prepush_refuses_disallowed_remote
  test_prepush_new_branch_scans_only_new_commits
  test_prepush_delete_checks_remote_not_content
  test_prepush_refuses_tag_on_private_commit
  test_prepush_runs_from_linked_worktree
  test_gitignore_entries_reported_by_line
  test_gitignore_fix_moves_entries_and_covers_them
  test_gitignore_fix_adds_never_publish_key
  test_allowlist_check_exact_match
  test_allowlist_cap_names_oldest_unused
  test_allowlisted_finding_suppressed_and_logged
  test_commit_check_performance
  test_push_range_checks_each_commit
  test_push_range_skips_commits_on_other_remote_refs
  test_push_new_ref_scans_only_unpushed_commits
  test_push_new_ref_without_remote_refs_scans_all
  test_push_tag_range_covered
  test_push_message_text_and_file_checked
  test_once_marker_skips_second_check_of_same_push
  test_once_marker_never_records_a_refusal
  test_passed_push_sets_first_push_marker
  test_remote_state_fork_of_public_refused
  test_remote_state_visibility_mismatch_refused
  test_remote_state_match_passes_with_one_call
  test_remote_state_other_host_reports_only
  test_remote_state_unreachable_uncached_refused
  test_remote_state_fresh_cache_used_without_call
  test_remote_state_stale_cache_refused_when_down
  test_remote_state_live_result_cached
  test_remote_state_slow_host_times_out
  test_resolve_push_url
  test_push_allowed_exact_and_prefix
  test_push_refused_when_not_allowed
  test_push_judged_by_push_url_not_fetch_url
  test_push_no_allowed_list_reports_only
  test_push_no_policy_allows
  test_commit_hash_report_by_default
  test_commit_hash_blocks_when_policy_says
  test_commit_home_paths
  test_commit_author_email_mismatch_names_source
  test_commit_author_email_env_source
  test_commit_author_email_match_passes
  test_commit_never_prints_matched_text_or_calls_network
  test_commit_placeholders_and_selectors_zero_findings
  test_commit_no_policy_allows
  test_commit_never_publish_prefix_and_exact
  test_commit_never_publish_already_tracked
  test_commit_worktree_folder_not_scanned
  test_commit_secret_formats_added_lines_only
  test_commit_private_terms_case_insensitive
  test_cache_put_then_get
  test_cache_keeps_other_urls_and_overwrites_same
  test_cache_get_unknown_or_corrupt
  test_first_push_marker
  test_once_marker_ttl_and_hashed_name
  test_allowlist_load
  test_allowlist_missing_file
  test_policy_path_in_plain_repo
  test_policy_dir_in_plain_repo
  test_policy_path_same_from_worktree
  test_policy_path_outside_repo_fails
  test_read_policy_missing_reports_one_line
  test_read_policy_valid_block
  test_read_policy_commit_hashes_defaults_to_report
  test_read_policy_errors_reported_not_blocking
  test_read_policy_missing_closing_fence
  test_read_policy_no_block
  test_read_policy_resets_between_calls
)

main() {
  setup
  # shellcheck source=./privacy-policy-lib.sh
  . "$LIB" || { echo "FAIL: cannot source $LIB"; exit 1; }
  local t
  for t in "${TESTS[@]}"; do
    "$t"
  done
  printf 'privacy-policy-lib: %d passed, %d failed\n' "$PASS" "$FAIL"
  [ "$FAIL" -eq 0 ]
}

main "$@"
