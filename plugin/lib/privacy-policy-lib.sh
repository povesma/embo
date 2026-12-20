#!/usr/bin/env bash
# privacy-policy-lib.sh — shared privacy checker for commits and pushes.
# Sourced by the installed git hooks (pre-commit, pre-push), the Claude
# Code hook privacy-guard.sh, and bin/embo-deliver. Bash 3.2 compatible:
# no associative arrays, no mapfile, no ${var,,}.
#
# All state lives in the repository's shared git folder, which git never
# tracks, so the policy cannot be committed by accident:
#   <git-common-dir>/embo/privacy-policy.conf

PPL_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ppl_policy_path() {
  local common
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  [ -n "$common" ] || return 1
  if [ "${1:-}" = dir ]; then
    printf '%s/embo\n' "$common"
  else
    printf '%s/embo/privacy-policy.conf\n' "$common"
  fi
}

# Messages go to stderr and never echo policy entries: the policy is
# private, while the session transcript that shows these lines is not.
ppl__note() {
  printf 'privacy-policy: %s\n' "$1" >&2
}

ppl__trim() {
  PPL__T="$1"
  PPL__T="${PPL__T#"${PPL__T%%[![:space:]]*}"}"
  PPL__T="${PPL__T%"${PPL__T##*[![:space:]]}"}"
}

ppl__valid_regex() {
  [[ "" =~ $1 ]]
  [ $? -ne 2 ]
}

ppl__path_problem() {
  case "$1" in
    "") printf 'empty path' ;;
    /*) printf 'path must be relative to the repository root' ;;
    ..|../*|*/..|*/../*) printf 'path must not contain ..' ;;
    *[\*\?\[]*) printf 'globs are not supported; use a prefix ending in / or an exact path' ;;
    *) return 1 ;;
  esac
}

ppl__add_item() {
  local list="$1" item="$2" n="$3" problem
  case "$list" in
    allowed-remotes)
      PPL_ALLOWED_REMOTES[${#PPL_ALLOWED_REMOTES[@]}]="$item" ;;
    never-publish)
      if problem="$(ppl__path_problem "$item")"; then
        ppl__note "line $n: $problem; entry ignored"
      else
        PPL_NEVER_PUBLISH[${#PPL_NEVER_PUBLISH[@]}]="$item"
      fi ;;
    private-terms)
      if ppl__valid_regex "$item"; then
        PPL_PRIVATE_TERMS[${#PPL_PRIVATE_TERMS[@]}]="$item"
      else
        ppl__note "line $n: invalid extended regex; entry ignored"
      fi ;;
  esac
}

ppl__set_key() {
  local key="$1" value="$2" n="$3"
  PPL__LIST=""
  case "$key" in
    allowed-remotes|never-publish|private-terms)
      if [ -n "$value" ]; then
        ppl__note "line $n: $key takes a list of '- ' items on the lines below"
        PPL__LIST="skip"
      else
        PPL__LIST="$key"
      fi ;;
    visibility)
      case "$value" in
        public|private) PPL_VISIBILITY="$value" ;;
        *) ppl__note "line $n: visibility must be public or private" ;;
      esac ;;
    commit-hashes)
      case "$value" in
        report|block) PPL_COMMIT_HASHES="$value" ;;
        *) ppl__note "line $n: commit-hashes must be report or block" ;;
      esac ;;
    author-email)
      if [ -n "$value" ] && ppl__valid_regex "$value"; then
        PPL_AUTHOR_EMAIL="$value"
      else
        ppl__note "line $n: author-email must be a valid extended regex"
      fi ;;
    *)
      ppl__note "line $n: unknown key"
      PPL__LIST="skip" ;;
  esac
}

ppl__parse_line() {
  local raw="$1" n="$2" key value
  ppl__trim "$raw"
  case "$PPL__T" in
    ""|"#"*) return ;;
    "- "*|"-")
      ppl__trim "${PPL__T#-}"
      case "$PPL__LIST" in
        "") ppl__note "line $n: list item outside a list key" ;;
        skip) ;;
        *) ppl__add_item "$PPL__LIST" "$PPL__T" "$n" ;;
      esac ;;
    *:*)
      key="${PPL__T%%:*}"
      ppl__trim "${PPL__T#*:}"
      value="$PPL__T"
      ppl__set_key "$key" "$value" "$n" ;;
    *) ppl__note "line $n: not a 'key: value' line or a '- ' list item" ;;
  esac
}

# Loads the policy into PPL_VISIBILITY, PPL_AUTHOR_EMAIL,
# PPL_COMMIT_HASHES and the arrays PPL_ALLOWED_REMOTES,
# PPL_NEVER_PUBLISH, PPL_PRIVATE_TERMS. Returns 1, with a one-line
# notice, when there is no policy; never fails on a malformed policy.
ppl_read_policy() {
  local path line n=0 state=outside
  PPL_AL_FILE=()
  PPL_VISIBILITY=""
  PPL_AUTHOR_EMAIL=""
  PPL_COMMIT_HASHES="report"
  PPL_ALLOWED_REMOTES=()
  PPL_NEVER_PUBLISH=()
  PPL_PRIVATE_TERMS=()
  PPL__LIST=""
  if ! path="$(ppl_policy_path)"; then
    ppl__note "not inside a git repository; no privacy policy applies"
    return 1
  fi
  if [ ! -f "$path" ]; then
    ppl__note "no privacy policy for this repository; checks skipped"
    return 1
  fi
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    ppl__trim "$line"
    case "$state" in
      outside)
        [ "$PPL__T" = '```privacy-policy' ] && state=inside ;;
      inside)
        if [ "$PPL__T" = '```' ]; then
          state=closed
          break
        fi
        ppl__parse_line "$line" "$n" ;;
    esac
  done < "$path"
  case "$state" in
    outside)
      ppl__note "no privacy-policy block in the policy file; checks skipped"
      return 1 ;;
    inside)
      ppl__note "line $n: no closing fence for the privacy-policy block" ;;
  esac
  ppl_allowlist_load
  return 0
}

# Pinned secret formats (POSIX extended regex, matched case-sensitively
# against added lines only). Specific formats only, so placeholder
# templates such as .env.example produce no findings.
PPL_SECRET_PATTERNS=(
  '(AKIA|ASIA)[0-9A-Z]{16}'
  'gh[pousr]_[A-Za-z0-9]{36,}'
  'github_pat_[A-Za-z0-9_]{22,}'
  'xox[abprs]-[A-Za-z0-9-]{10,}'
  '-----BEGIN [A-Z ]*PRIVATE KEY-----'
  'AIza[0-9A-Za-z_-]{35}'
  'sk-(proj-|ant-)?[A-Za-z0-9_-]{32,}'
  '(sk|rk)_live_[0-9A-Za-z]{20,}'
  'eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}'
)

# Prints one finding as "<file>[:<line>]: <check>" — never the matched
# text. A non-blocking finding gets " (report only)"; a blocking one
# sets PPL__BLOCK=1.
#
# ppl__finding <file> <line> <check> <blocking> [<matched line>]
# An allow-list entry for the same file, base check and fingerprint of
# the matched line (the file name when there is no line) suppresses it.
ppl__finding() {
  local loc="$1" base fp
  if [ "${#PPL_AL_FILE[@]}" -gt 0 ]; then
    base="${3%% in commit *}"
    fp="$(ppl__hash "${5-$1}")"
    ppl_allowlist_check "$1" "$base" "$fp" && return 0
  fi
  [ -n "$2" ] && loc="$1:$2"
  PPL__FINDINGS=$((${PPL__FINDINGS:-0} + 1))
  if [ "$4" = 1 ]; then
    printf '%s: %s\n' "$loc" "$3"
    PPL__BLOCK=1
  else
    printf '%s: %s (report only)\n' "$loc" "$3"
  fi
}

# A never-publish entry ending in / is a folder prefix; any other entry
# is an exact path.
ppl__path_matches() {
  case "$2" in
    */) case "$1" in "$2"*) return 0 ;; esac ;;
    *) [ "$1" = "$2" ] && return 0 ;;
  esac
  return 1
}

ppl__check_staged_paths() {
  local names f e tracked nl
  [ "${#PPL_NEVER_PUBLISH[@]}" -gt 0 ] || return 0
  nl="$(printf '\nx')"
  nl="${nl%x}"
  names="$(git -c core.quotePath=false diff --cached --name-only --diff-filter=ACMR)" || return 2
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    for e in "${PPL_NEVER_PUBLISH[@]}"; do
      if ppl__path_matches "$f" "$e"; then
        ppl__finding "$f" "" "never-publish path" 1
        break
      fi
    done
  done <<EOF
$names
EOF
  for e in "${PPL_NEVER_PUBLISH[@]}"; do
    tracked="$(git -c core.quotePath=false --literal-pathspecs ls-files -- "$e")" || return 2
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      case "$nl$names$nl" in *"$nl$f$nl"*) continue ;; esac
      ppl__finding "$f" "" "never-publish path, already tracked" 0
    done <<EOF
$tracked
EOF
  done
}

# Succeeds when a .gitignore entry names a never-publish path (or a
# path under one) or matches a private term: committing it would
# disclose the structure the policy hides.
ppl__ignore_entry_private() {
  local e="$1" n np t
  e="${e#/}"
  e="${e%/}"
  if [ "${#PPL_NEVER_PUBLISH[@]}" -gt 0 ]; then
    for np in "${PPL_NEVER_PUBLISH[@]}"; do
      n="${np%/}"
      [ "$e" = "$n" ] && return 0
      case "$e" in "$n"/*) return 0 ;; esac
    done
  fi
  if [ "${#PPL_PRIVATE_TERMS[@]}" -gt 0 ]; then
    for t in "${PPL_PRIVATE_TERMS[@]}"; do
      printf '%s\n' "$1" | grep -q -i -E -e "$t" && return 0
    done
  fi
  return 1
}

# Adds a moved ignore entry to the policy's never-publish list, unless
# an entry already covers it or it uses a glob (never-publish has none).
ppl__add_never_publish() {
  local item="${1#/}" np policy tmp
  case "$item" in
    *[\*\?\[]*)
      ppl__note "a moved entry uses a glob; never-publish takes no globs, so only the local ignore rule covers it"
      return 0 ;;
  esac
  if [ "${#PPL_NEVER_PUBLISH[@]}" -gt 0 ]; then
    for np in "${PPL_NEVER_PUBLISH[@]}"; do
      ppl__path_matches "$item" "$np" && return 0
    done
  fi
  policy="$(ppl_policy_path)" || return 2
  tmp="$policy.tmp.$$"
  awk -v item="  - $item" '
    state == 0 && /^[[:space:]]*```privacy-policy[[:space:]]*$/ { state = 1; print; next }
    state == 1 && /^[[:space:]]*never-publish:[[:space:]]*$/ { print; print item; added = 1; next }
    state == 1 && /^[[:space:]]*```[[:space:]]*$/ {
      if (!added) { print "never-publish:"; print item; added = 1 }
      state = 2
    }
    { print }
  ' "$policy" > "$tmp" && mv "$tmp" "$policy" || return 2
  PPL_NEVER_PUBLISH[${#PPL_NEVER_PUBLISH[@]}]="$item"
}

# ppl_check_gitignore [--fix] — reports root .gitignore entries that
# name private structure (report only, by line number). With --fix,
# moves them to the local exclude file (inside the git folder, never
# committed) and makes sure never-publish still covers them.
ppl_check_gitignore() {
  local fix="" top gi n=0 line keep="" exclude entry
  local moved=()
  [ "${1:-}" = --fix ] && fix=1
  top="$(git rev-parse --show-toplevel 2> /dev/null)" || return 2
  gi="$top/.gitignore"
  [ -f "$gi" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    case "$line" in
      ''|'#'*|'!'*) ;;
      *)
        if ppl__ignore_entry_private "$line"; then
          if [ -n "$fix" ]; then
            moved[${#moved[@]}]="$line"
            continue
          fi
          ppl__finding ".gitignore" "$n" "ignore entry names private structure" 0 "$line"
        fi ;;
    esac
    keep="$keep$line$PPL__NL"
  done < "$gi"
  [ -n "$fix" ] && [ "${#moved[@]}" -gt 0 ] || return 0
  exclude="$(git rev-parse --path-format=absolute --git-path info/exclude)" || return 2
  mkdir -p "$(dirname "$exclude")" || return 2
  for entry in "${moved[@]}"; do
    printf '%s\n' "$entry" >> "$exclude"
    ppl__add_never_publish "$entry" || return 2
  done
  printf '%s' "$keep" > "$gi.tmp.$$" && mv "$gi.tmp.$$" "$gi" || return 2
  ppl__note "moved ${#moved[@]} .gitignore entries to the local exclude file; commit the .gitignore change"
}

# Loads the added lines of a -U0 diff into the parallel arrays
# PPL__AF (file), PPL__AL (new line number) and PPL__AC (content).
# A crashed awk would otherwise look like a diff with no added lines.
ppl__load_added() {
  local rec rest tab recs
  tab="$(printf '\t')"
  PPL__AF=()
  PPL__AL=()
  PPL__AC=()
  if ! recs="$(printf '%s\n' "$1" | ppl__added_records)"; then
    ppl__note "could not read the added lines (awk failed); the check did not run"
    return 2
  fi
  [ -n "$recs" ] || return 0
  while IFS= read -r rec; do
    PPL__AF[${#PPL__AF[@]}]="${rec%%"$tab"*}"
    rest="${rec#*"$tab"}"
    PPL__AL[${#PPL__AL[@]}]="${rest%%"$tab"*}"
    PPL__AC[${#PPL__AC[@]}]="${rest#*"$tab"}"
  done <<EOF
$recs
EOF
}

ppl__added_records() {
  awk '
    /^diff --git / { inhunk = 0; file = ""; next }
    !inhunk && /^\+\+\+ / {
      file = substr($0, 5)
      if (file ~ /^"/) file = substr(file, 2, length(file) - 2)
      sub(/^b\//, "", file)
      next
    }
    /^@@ / { inhunk = 1; split($3, a, ","); line = substr(a[1], 2) + 0; next }
    inhunk && /^\+/ { print file "\t" line "\t" substr($0, 2); line++ }
  '
}

# ppl__scan_added <check> <blocking 1|0> <i|s> <pattern>... — one grep
# over all added lines; reports each matching line once. Returns 2 when
# grep fails (exit above 1): a crashed grep must never read as "no match".
ppl__scan_added() {
  local check="$1" block="$2" icase="$3" row p out rc
  local args=()
  shift 3
  [ $# -gt 0 ] || return 0
  [ "${#PPL__AC[@]}" -gt 0 ] || return 0
  args[0]="-n"
  args[1]="-E"
  [ "$icase" = i ] && args[2]="-i"
  for p in "$@"; do
    args[${#args[@]}]="-e"
    args[${#args[@]}]="$p"
  done
  out="$(printf '%s\n' "${PPL__AC[@]}" | grep "${args[@]}")"
  rc=$?
  if [ "$rc" -gt 1 ]; then
    ppl__note "could not run the check: $check (grep exit $rc); the check did not run"
    return 2
  fi
  [ -n "$out" ] || return 0
  while IFS= read -r row; do
    row="${row%%:*}"
    ppl__finding "${PPL__AF[row - 1]}" "${PPL__AL[row - 1]}" "$check" "$block" \
      "${PPL__AC[row - 1]}"
  done <<EOF
$out
EOF
}

# Home folders with a real-looking user name; "<you>" or "$USER"
# placeholders do not match.
PPL_HOME_PATTERNS=(
  '/Users/[A-Za-z0-9_][A-Za-z0-9._-]*'
  '/home/[A-Za-z0-9_][A-Za-z0-9._-]*'
  '[A-Za-z]:\\[Uu]sers\\[A-Za-z0-9_][A-Za-z0-9._-]*'
)

# A full 40-character hash, not part of a longer hex run (a SHA-256
# value is not a commit hash).
PPL_HASH_PATTERN='(^|[^0-9a-f])[0-9a-f]{40}([^0-9a-f]|$)'

# ppl__scan_content [suffix] — runs every content check over the loaded
# lines; the suffix (" in commit <id>") is appended to each check name.
ppl__scan_content() {
  local sfx="${1:-}" hash_block=0
  [ "$PPL_COMMIT_HASHES" = block ] && hash_block=1
  ppl__scan_added "secret-format$sfx" 1 s "${PPL_SECRET_PATTERNS[@]}" || return 2
  if [ "${#PPL_PRIVATE_TERMS[@]}" -gt 0 ]; then
    ppl__scan_added "private-term$sfx" 1 i "${PPL_PRIVATE_TERMS[@]}" || return 2
  fi
  ppl__scan_added "home-path$sfx" 1 s "${PPL_HOME_PATTERNS[@]}" || return 2
  ppl__scan_added "commit-hash$sfx" "$hash_block" s "$PPL_HASH_PATTERN" || return 2
}

# Loads free text (a commit message, a PR body) as numbered lines under
# one label, so the content checks can run over it.
ppl__load_text() {
  local n=0 line
  PPL__AF=()
  PPL__AL=()
  PPL__AC=()
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    PPL__AF[${#PPL__AF[@]}]="$1"
    PPL__AL[${#PPL__AL[@]}]="$n"
    PPL__AC[${#PPL__AC[@]}]="$line"
  done <<EOF
$2
EOF
}

ppl__match_icase() {
  local rc
  if shopt -q nocasematch; then
    [[ $1 =~ $2 ]]
    return
  fi
  shopt -s nocasematch
  [[ $1 =~ $2 ]]
  rc=$?
  shopt -u nocasematch
  return $rc
}

# Compares the author address git will record with the policy pattern.
# The finding names where the address came from, never the address.
ppl__check_author_email() {
  local ident email source
  [ -n "$PPL_AUTHOR_EMAIL" ] || return 0
  ident="$(git var GIT_AUTHOR_IDENT)" || return 2
  email="${ident#*<}"
  email="${email%%>*}"
  if [ -n "${GIT_AUTHOR_EMAIL:-}" ]; then
    source="GIT_AUTHOR_EMAIL"
  else
    source="git config user.email"
  fi
  if ! ppl__match_icase "$email" "^($PPL_AUTHOR_EMAIL)\$"; then
    ppl__finding "author identity ($source)" "" \
      "author-email does not match the policy" 1
  fi
}

# Checks the staged changes against the policy. Prints findings on
# stdout. Returns 0 (nothing blocking, or no policy), 1 (blocking
# finding) or 2 (internal error — each layer decides what that means).
ppl_check_commit() {
  local diff
  ppl_read_policy || return 0
  PPL__BLOCK=0
  ppl__check_staged_paths || return 2
  ppl_check_gitignore || return 2
  diff="$(git -c core.quotePath=false diff --cached -U0 --no-color \
    --no-ext-diff --diff-filter=ACMR)" || return 2
  ppl__load_added "$diff" || return 2
  ppl__scan_content || return 2
  ppl__check_author_email || return 2
  [ "$PPL__BLOCK" = 1 ] && return 1
  return 0
}

# Prints the URL a push to <remote> really goes to: the separate push
# URL when set, with insteadOf/pushInsteadOf rewrites applied. A URL
# given in place of a remote name is used as is.
ppl_resolve_push_url() {
  local url
  if url="$(git remote get-url --push "$1" 2> /dev/null)" && [ -n "$url" ]; then
    printf '%s\n' "$url"
    return 0
  fi
  case "$1" in
    *:*|*/*) printf '%s\n' "$1"; return 0 ;;
  esac
  return 1
}

# An allowed-remotes entry ending in / is a URL prefix; any other entry
# must equal the resolved push URL exactly.
ppl__remote_allowed() {
  local e
  for e in "${PPL_ALLOWED_REMOTES[@]}"; do
    case "$e" in
      */) case "$1" in "$e"*) return 0 ;; esac ;;
      *) [ "$1" = "$e" ] && return 0 ;;
    esac
  done
  return 1
}

ppl__check_remote_allowed() {
  local url="$1" label="$2"
  if [ "${#PPL_ALLOWED_REMOTES[@]}" -eq 0 ]; then
    ppl__finding "$label" "" "the policy has no allowed-remotes list" 0
  elif ! ppl__remote_allowed "$url"; then
    ppl__finding "$label" "" "push URL is not on the allowed-remotes list" 1
  fi
}

# A cached remote state younger than this is used without a network
# call; after it, an unreachable host refuses the push.
PPL_CACHE_WINDOW=900
PPL_GH_TIMEOUT_DEFAULT=10

# A passed check of one exact push lets a second layer skip repeating
# it for this many seconds. A refusal is never recorded.
PPL_ONCE_TTL=10
PPL__NL=$'\n'

# ppl__with_timeout <seconds> <out-file> <command>... — output goes to
# a file, not a pipe, so a helper process left behind by a killed
# command cannot hold the caller open.
ppl__with_timeout() {
  local secs="$1" out="$2" pid watcher rc
  shift 2
  "$@" > "$out" 2> /dev/null &
  pid=$!
  ( sleep "$secs"; kill "$pid" ) > /dev/null 2>&1 &
  watcher=$!
  wait "$pid"
  rc=$?
  kill "$watcher" > /dev/null 2>&1
  return $rc
}

ppl__github_slug() {
  local u="$1" path
  case "$u" in
    git@github.com:*) path="${u#git@github.com:}" ;;
    ssh://git@github.com/*) path="${u#ssh://git@github.com/}" ;;
    https://github.com/*) path="${u#https://github.com/}" ;;
    https://*@github.com/*) path="${u#https://*@github.com/}" ;;
    *) return 1 ;;
  esac
  path="${path%/}"
  path="${path%.git}"
  case "$path" in
    */*/*|/*|*/) return 1 ;;
    ?*/?*) printf '%s\n' "$path" ;;
    *) return 1 ;;
  esac
}

ppl__gh_view() {
  local out rc
  out="$(ppl__state_dir)/gh-out.$$" || return 1
  ppl__with_timeout "${PPL_GH_TIMEOUT:-$PPL_GH_TIMEOUT_DEFAULT}" "$out" \
    gh repo view "$1" --json "$2"
  rc=$?
  [ $rc -eq 0 ] && cat "$out"
  rm -f "$out"
  return $rc
}

ppl__lower() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

# ppl_remote_state <push-url> — sets PPL_RS_VISIBILITY (lower case),
# PPL_RS_ISFORK (true|false) and PPL_RS_PARENT_VISIBILITY. Returns 0
# when known, 1 when the host did not answer and no fresh cache exists,
# 3 when the host is not GitHub. Notes never name the repository.
ppl_remote_state() {
  local url="$1" slug entry checked now json parent pjson
  PPL_RS_VISIBILITY=""
  PPL_RS_ISFORK=false
  PPL_RS_PARENT_VISIBILITY=""
  slug="$(ppl__github_slug "$url")" || return 3
  now="$(ppl__now)"
  if entry="$(ppl_cache_get "$url")"; then
    checked="$(printf '%s' "$entry" | jq -r '.checkedAt')"
    if [ $((now - checked)) -ge 0 ] && [ $((now - checked)) -lt "$PPL_CACHE_WINDOW" ]; then
      PPL_RS_VISIBILITY="$(printf '%s' "$entry" | jq -r '.visibility')"
      PPL_RS_ISFORK="$(printf '%s' "$entry" | jq -r '.isFork')"
      PPL_RS_PARENT_VISIBILITY="$(printf '%s' "$entry" | jq -r '.parentVisibility // empty')"
      ppl__note "remote state: from cache (checked $((now - checked))s ago)"
      return 0
    fi
  fi
  if ! json="$(ppl__gh_view "$slug" isFork,visibility,parent)"; then
    ppl__note "remote state: the host did not answer"
    return 1
  fi
  PPL_RS_VISIBILITY="$(ppl__lower "$(printf '%s' "$json" | jq -r '.visibility // empty')")"
  [ -n "$PPL_RS_VISIBILITY" ] || return 1
  PPL_RS_ISFORK="$(printf '%s' "$json" | jq -r '.isFork == true')"
  if [ "$PPL_RS_ISFORK" = true ]; then
    PPL_RS_PARENT_VISIBILITY="$(ppl__lower "$(printf '%s' "$json" | jq -r '.parent.visibility // empty')")"
    parent="$(printf '%s' "$json" | jq -r 'if .parent.owner.login and .parent.name then "\(.parent.owner.login)/\(.parent.name)" else empty end')"
    if [ -z "$PPL_RS_PARENT_VISIBILITY" ] && [ -n "$parent" ]; then
      if ! pjson="$(ppl__gh_view "$parent" visibility)"; then
        ppl__note "remote state: the host did not answer for the parent repository"
        return 1
      fi
      PPL_RS_PARENT_VISIBILITY="$(ppl__lower "$(printf '%s' "$pjson" | jq -r '.visibility // empty')")"
    fi
  fi
  ppl_cache_put "$url" "$PPL_RS_VISIBILITY" "$PPL_RS_ISFORK" \
    "$PPL_RS_PARENT_VISIBILITY" "$now"
  ppl__note "remote state: read live from the host"
  return 0
}

ppl__check_remote_state() {
  local url="$1" label="$2" rc
  ppl_remote_state "$url"
  rc=$?
  case $rc in
    3)
      if [ -n "$PPL_VISIBILITY" ]; then
        ppl__finding "$label" "" "cannot read the visibility of this host" 0
      fi ;;
    0)
      if [ -n "$PPL_VISIBILITY" ] && [ "$PPL_RS_VISIBILITY" != "$PPL_VISIBILITY" ]; then
        ppl__finding "$label" "" \
          "visibility is $PPL_RS_VISIBILITY but the policy declares $PPL_VISIBILITY" 1
      fi
      if [ "$PPL_RS_ISFORK" = true ] && [ "$PPL_RS_PARENT_VISIBILITY" = public ]; then
        ppl__finding "$label" "" \
          "a fork of a public repository: its commits are reachable through the public parent" 1
      fi ;;
    *)
      ppl__finding "$label" "" \
        "could not read the visibility from the host, and it was not checked in the last $((PPL_CACHE_WINDOW / 60)) minutes" 1 ;;
  esac
}

# ppl_check_push --remote <name> [--url <url>] [--range <A..B>]...
#   [--new <sha>]... [--message <text>]... [--message-file <path>]...
# Checks one push. Prints findings on stdout; returns 0 (nothing
# blocking, or no policy), 1 (blocking finding) or 2 (internal error).
ppl_check_push() {
  local remote="" url="" label commits msgtext m body key="" c nl="$PPL__NL"
  local total n=0 start
  PPL__RANGES=()
  PPL__NEWS=()
  PPL__MSGS=()
  PPL__MSGFILES=()
  while [ $# -gt 0 ]; do
    if [ $# -lt 2 ]; then
      ppl__note "ppl_check_push: $1 needs a value"
      return 2
    fi
    case "$1" in
      --remote) remote="$2" ;;
      --url) url="$2" ;;
      --range) PPL__RANGES[${#PPL__RANGES[@]}]="$2" ;;
      --new) PPL__NEWS[${#PPL__NEWS[@]}]="$2" ;;
      --message) PPL__MSGS[${#PPL__MSGS[@]}]="$2" ;;
      --message-file) PPL__MSGFILES[${#PPL__MSGFILES[@]}]="$2" ;;
      *) ppl__note "ppl_check_push: unknown argument $1"; return 2 ;;
    esac
    shift 2
  done
  if [ -z "$remote" ]; then
    ppl__note "ppl_check_push: --remote is required"
    return 2
  fi
  ppl_read_policy || return 0
  PPL__BLOCK=0
  if [ -z "$url" ] && ! url="$(ppl_resolve_push_url "$remote")"; then
    ppl__note "cannot resolve the push URL of remote $remote"
    return 2
  fi
  label="remote $remote"
  if ! commits="$(ppl__push_commits)"; then
    ppl__note "cannot list the commits being pushed"
    return 2
  fi
  ppl__collect_messages || return 2
  msgtext="$PPL__MSGTEXT"
  if [ -n "$commits$msgtext" ]; then
    key="$url$nl$commits$nl$(ppl__hash "$msgtext")"
    if ppl_once_fresh "$key" "$PPL_ONCE_TTL"; then
      ppl__note "this push was already checked moments ago by another layer; passing"
      return 0
    fi
  fi
  ppl__check_remote_allowed "$url" "$label"
  ppl__check_remote_state "$url" "$label"
  ppl__check_first_push_hooks "$label"
  total="$(printf '%s\n' "$commits" | grep -c .)"
  start=$SECONDS
  while IFS= read -r c; do
    [ -n "$c" ] || continue
    ppl__scan_commit "$c" || return 2
    n=$((n + 1))
    if [ $((n % PPL_PUSH_PROGRESS_EVERY)) -eq 0 ]; then
      ppl__note "scanned $n of $total commits ($((SECONDS - start))s)"
    fi
  done <<EOF
$commits
EOF
  ppl__scan_messages || return 2
  [ "$PPL__BLOCK" = 1 ] && return 1
  [ -n "$key" ] && ppl_once_set "$key"
  ppl_first_push_marker set
  return 0
}

# Before a repository's first push, reports missing or changed hooks
# (report only). Skipped when this library is the copy an installed git
# hook runs — the hooks are evidently active then.
ppl__check_first_push_hooks() {
  local hs
  ppl_first_push_marker check && return 0
  [ -f "$PPL_LIB_DIR/$PPL_HOOK_LIB" ] && return 0
  hs="$(ppl_hook_state 2> /dev/null)"
  [ "$hs" = installed ] && return 0
  ppl__finding "$1" "" "first push from this repository while the privacy hooks are $hs" 0
}

# Reads PPL__MSGS (texts) and PPL__MSGFILES (paths) into PPL__MSGTEXTS,
# one entry per message, and PPL__MSGTEXT (all of them joined, for the
# once-marker key). Returns 2 when a message file cannot be read.
ppl__collect_messages() {
  local m body
  PPL__MSGTEXT=""
  PPL__MSGTEXTS=()
  if [ "${#PPL__MSGS[@]}" -gt 0 ]; then
    for m in "${PPL__MSGS[@]}"; do
      PPL__MSGTEXTS[${#PPL__MSGTEXTS[@]}]="$m"
      PPL__MSGTEXT="$PPL__MSGTEXT$m$PPL__NL"
    done
  fi
  if [ "${#PPL__MSGFILES[@]}" -gt 0 ]; then
    for m in "${PPL__MSGFILES[@]}"; do
      if ! body="$(cat "$m" 2> /dev/null)"; then
        ppl__note "cannot read a message file passed to the check"
        return 2
      fi
      PPL__MSGTEXTS[${#PPL__MSGTEXTS[@]}]="$body"
      PPL__MSGTEXT="$PPL__MSGTEXT$body$PPL__NL"
    done
  fi
}

# Each message is checked on its own, so line numbers refer to it.
ppl__scan_messages() {
  local m
  [ "${#PPL__MSGTEXTS[@]}" -gt 0 ] || return 0
  for m in "${PPL__MSGTEXTS[@]}"; do
    ppl__load_text "message" "$m"
    ppl__scan_content || return 2
  done
}

# ppl_check_text [--message <text>]... [--message-file <path>]...
# Content checks only, for text that is published without a push of
# its own (commit messages before the commit, PR bodies, release
# notes). Returns 0 / 1 (blocking finding) / 2 (internal error).
ppl_check_text() {
  PPL__MSGS=()
  PPL__MSGFILES=()
  while [ $# -gt 0 ]; do
    if [ $# -lt 2 ]; then
      ppl__note "ppl_check_text: $1 needs a value"
      return 2
    fi
    case "$1" in
      --message) PPL__MSGS[${#PPL__MSGS[@]}]="$2" ;;
      --message-file) PPL__MSGFILES[${#PPL__MSGFILES[@]}]="$2" ;;
      *) ppl__note "ppl_check_text: unknown argument $1"; return 2 ;;
    esac
    shift 2
  done
  ppl_read_policy || return 0
  PPL__BLOCK=0
  ppl__collect_messages || return 2
  ppl__scan_messages || return 2
  [ "$PPL__BLOCK" = 1 ] && return 1
  return 0
}

# The one place that builds a Claude Code PreToolUse refusal.
ppl_emit_deny() {
  jq -n --arg r "$1" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse", permissionDecision:"deny", permissionDecisionReason:$r}}'
}

# Allows the call and hands the model a note.
ppl_emit_context() {
  jq -n --arg c "$1" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse", additionalContext:$c}}'
}

# Prints every commit the push sends, sorted and without repeats: each
# --range A..B and each --new <sha>, minus what any remote-tracking ref
# already has.
ppl__push_commits() {
  local r out=""
  if [ "${#PPL__RANGES[@]}" -gt 0 ]; then
    for r in "${PPL__RANGES[@]}"; do
      out="$out$(git rev-list "$r" --not --remotes --)" || return 1
      out="$out$PPL__NL"
    done
  fi
  if [ "${#PPL__NEWS[@]}" -gt 0 ]; then
    for r in "${PPL__NEWS[@]}"; do
      out="$out$(git rev-list "$r" --not --remotes --)" || return 1
      out="$out$PPL__NL"
    done
  fi
  printf '%s' "$out" | sed '/^$/d' | sort -u
}

ppl__check_names() {
  local names="$1" sfx="$2" f e
  [ "${#PPL_NEVER_PUBLISH[@]}" -gt 0 ] || return 0
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    for e in "${PPL_NEVER_PUBLISH[@]}"; do
      if ppl__path_matches "$f" "$e"; then
        ppl__finding "$f" "" "never-publish path$sfx" 1
        break
      fi
    done
  done <<EOF
$names
EOF
}

# Checks one pushed commit: its paths and added lines (merge commits are
# skipped for these, since the commits they bring in are checked on
# their own), its message and its author address.
ppl__scan_commit() {
  local c="$1" short parents names diff msg email
  if [ "${PPL__FULL_IDS:-0}" = 1 ]; then
    short="$c"
  else
    short="$(git rev-parse --short=8 "$c")" || return 2
  fi
  parents="$(git rev-list --parents -n 1 "$c")" || return 2
  set -- $parents
  if [ $# -le 2 ]; then
    names="$(git -c core.quotePath=false diff-tree --no-commit-id --name-only \
      -r --root --diff-filter=ACMR "$c")" || return 2
    ppl__check_names "$names" " in commit $short"
    diff="$(git -c core.quotePath=false diff-tree -p -U0 --no-color \
      --no-ext-diff --no-commit-id --root --diff-filter=ACMR "$c")" || return 2
    ppl__load_added "$diff" || return 2
    ppl__scan_content " in commit $short" || return 2
  fi
  msg="$(git log -1 --format=%B "$c")" || return 2
  ppl__load_text "commit $short message" "$msg"
  ppl__scan_content || return 2
  if [ -n "$PPL_AUTHOR_EMAIL" ]; then
    email="$(git log -1 --format=%ae "$c")" || return 2
    if ! ppl__match_icase "$email" "^($PPL_AUTHOR_EMAIL)\$"; then
      ppl__finding "commit $short author" "" "author-email does not match the policy" 1
    fi
  fi
}

PPL_HOOKS="pre-commit pre-push"
PPL_HOOK_LIB="embo-privacy-policy-lib.sh"

# Prints the repository's hooks folder; returns 2 (with a note) when it
# lies outside the repository's common git folder — inside the working
# tree it would be committed, elsewhere it would affect other
# repositories.
ppl__hooks_dir() {
  local hooks common
  hooks="$(git rev-parse --path-format=absolute --git-path hooks 2> /dev/null)" || return 2
  common="$(git rev-parse --path-format=absolute --git-common-dir 2> /dev/null)" || return 2
  case "$hooks/" in
    "$common"/*) printf '%s\n' "$hooks" ;;
    *)
      ppl__note "the hooks folder is outside this repository's git folder (core.hooksPath); embo will not write there"
      return 2 ;;
  esac
}

# Installs the pre-commit and pre-push hooks plus a copy of this library
# into the repository's hooks folder. An existing different hook is kept
# as <hook>.before-embo and runs first.
ppl_install_hooks() {
  local hooks h src
  hooks="$(ppl__hooks_dir)" || return 2
  mkdir -p "$hooks" || return 2
  cp "$PPL_LIB_DIR/privacy-policy-lib.sh" "$hooks/$PPL_HOOK_LIB" || return 2
  for h in $PPL_HOOKS; do
    src="$PPL_LIB_DIR/../githooks/$h"
    if [ -e "$hooks/$h" ] && ! cmp -s "$src" "$hooks/$h"; then
      if [ -e "$hooks/$h.before-embo" ]; then
        ppl__note "$h: both a hook and an earlier chained hook exist; left unchanged"
        return 2
      fi
      mv "$hooks/$h" "$hooks/$h.before-embo" || return 2
      ppl__note "$h: the existing hook now runs first, as $h.before-embo"
    fi
    cp "$src" "$hooks/$h" && chmod +x "$hooks/$h" || return 2
  done
}

# A progress line every this many commits during a history scan.
PPL_SCAN_PROGRESS_EVERY=200
# The same for the commits of one push.
PPL_PUSH_PROGRESS_EVERY=50

# ppl_scan_history [<rev-list arguments>...] — manual leak search over
# commits already made (default: every commit, --all). Never run from a
# hook. Findings carry the full 40-character commit hash, for the
# session only; nothing is written. Returns 0 (nothing blocking found),
# 1 (findings) or 2 (internal error).
ppl_scan_history() {
  local commits total n=0 c start rc=0 before hit=0
  if ! ppl_read_policy 2> /dev/null; then
    ppl__note "no privacy policy: scanning for secret formats and home paths only"
  fi
  PPL__BLOCK=0
  PPL__FINDINGS=0
  [ $# -gt 0 ] || set -- --all
  if ! commits="$(git rev-list "$@" --)"; then
    ppl__note "cannot list the commits to scan"
    return 2
  fi
  total="$(printf '%s\n' "$commits" | grep -c .)"
  start=$SECONDS
  PPL__FULL_IDS=1
  while IFS= read -r c; do
    [ -n "$c" ] || continue
    n=$((n + 1))
    before=$PPL__FINDINGS
    ppl__scan_commit "$c" || { rc=2; break; }
    [ "$PPL__FINDINGS" -gt "$before" ] && hit=$((hit + 1))
    if [ $((n % PPL_SCAN_PROGRESS_EVERY)) -eq 0 ]; then
      ppl__note "scanned $n of $total commits ($((SECONDS - start))s)"
    fi
  done <<EOF
$commits
EOF
  PPL__FULL_IDS=0
  [ "$rc" = 2 ] && return 2
  printf 'privacy scan: %d findings in %d of %d commits scanned.\n' \
    "$PPL__FINDINGS" "$hit" "$total"
  if [ "$PPL__FINDINGS" -gt 0 ]; then
    printf '%s\n' "Commits listed above may already be public. Pushing more commits does not remove them, and rewriting history does not remove copies the host keeps. Keep these full hashes in this session only - never write them into a committed file - and ask the host's support to purge the commits (GitHub: contact GitHub Support, see their \"removing sensitive data\" guide)."
  fi
  [ "$PPL__BLOCK" = 1 ] && return 1
  return 0
}

# The remote a plain `git push` from the current branch goes to.
ppl_default_push_remote() {
  local cur r
  cur="$(git symbolic-ref --short -q HEAD 2> /dev/null)"
  if [ -n "$cur" ]; then
    r="$(git config "branch.$cur.pushRemote" 2> /dev/null)" && [ -n "$r" ] && { printf '%s\n' "$r"; return; }
  fi
  r="$(git config remote.pushDefault 2> /dev/null)" && [ -n "$r" ] && { printf '%s\n' "$r"; return; }
  if [ -n "$cur" ]; then
    r="$(git config "branch.$cur.remote" 2> /dev/null)" && [ -n "$r" ] && { printf '%s\n' "$r"; return; }
  fi
  printf 'origin\n'
}

# One line for the start of work in a repository: policy state, the
# push remote's live visibility and fork status, hook state. Runs with
# or without a policy, never blocks, never writes a policy.
ppl_report_repo_start() {
  local policy remote url state hooks rc
  if ppl_read_policy 2> /dev/null; then
    policy="privacy policy present"
  else
    policy="no privacy policy (embo checks nothing until one exists)"
  fi
  remote="$(ppl_default_push_remote)"
  if ! url="$(git remote get-url --push "$remote" 2> /dev/null)"; then
    state="no remote yet"
  else
    ppl_remote_state "$url" 2> /dev/null
    rc=$?
    case $rc in
      0)
        state="remote $remote is $PPL_RS_VISIBILITY"
        if [ "$PPL_RS_ISFORK" = true ]; then
          if [ "$PPL_RS_PARENT_VISIBILITY" = public ]; then
            state="$state, a fork of a public repository, so it cannot become private"
          else
            state="$state, a fork of a ${PPL_RS_PARENT_VISIBILITY:-private} repository"
          fi
        fi ;;
      3) state="remote $remote: visibility unknown (not GitHub)" ;;
      *) state="remote $remote: visibility unknown (the host did not answer)" ;;
    esac
  fi
  hooks="$(ppl_hook_state 2> /dev/null)"
  printf 'privacy: %s; %s; hooks: %s\n' "$policy" "$state" "$hooks"
}

# Prints one word — installed, missing, changed (differs from the
# shipped copy), outside (hooks path embo will not write to) or
# no-repo — and succeeds only for installed. Call it from the plugin's
# copy of this library, which knows where the shipped hooks are.
ppl_hook_state() {
  local hooks h
  if ! git rev-parse --git-dir > /dev/null 2>&1; then
    echo no-repo
    return 1
  fi
  if ! hooks="$(ppl__hooks_dir 2> /dev/null)"; then
    echo outside
    return 1
  fi
  for h in $PPL_HOOKS $PPL_HOOK_LIB; do
    if [ ! -f "$hooks/$h" ]; then
      echo missing
      return 1
    fi
  done
  for h in $PPL_HOOKS; do
    if ! cmp -s "$PPL_LIB_DIR/../githooks/$h" "$hooks/$h"; then
      echo changed
      return 1
    fi
  done
  if ! cmp -s "$PPL_LIB_DIR/privacy-policy-lib.sh" "$hooks/$PPL_HOOK_LIB"; then
    echo changed
    return 1
  fi
  echo installed
}

# Current time in epoch seconds; PPL_NOW overrides it for tests.
ppl__now() {
  if [ -n "${PPL_NOW:-}" ]; then
    printf '%s\n' "$PPL_NOW"
  else
    date +%s
  fi
}

ppl__hash() {
  if command -v shasum > /dev/null 2>&1; then
    printf '%s' "$1" | shasum -a 256 | cut -d' ' -f1
  else
    printf '%s' "$1" | sha256sum | cut -d' ' -f1
  fi
}

ppl__state_dir() {
  local dir
  dir="$(ppl_policy_path dir)" || return 1
  mkdir -p "$dir" || return 1
  printf '%s\n' "$dir"
}

# Prints the cached remote state for a resolved push URL as one JSON
# object; returns 1 when there is no usable entry.
ppl_cache_get() {
  local dir file out
  dir="$(ppl_policy_path dir)" || return 1
  file="$dir/remote-cache.json"
  [ -f "$file" ] || return 1
  out="$(jq -c --arg u "$1" '.[$u] // empty' "$file" 2> /dev/null)" || return 1
  [ -n "$out" ] || return 1
  printf '%s\n' "$out"
}

# ppl_cache_put <push-url> <visibility> <isFork true|false>
#               <parent-visibility or ""> <checkedAt epoch>
ppl_cache_put() {
  local dir file tmp base='{}'
  case "$3" in true|false) ;; *) return 1 ;; esac
  dir="$(ppl__state_dir)" || return 1
  file="$dir/remote-cache.json"
  if [ -f "$file" ]; then
    if jq -e 'type == "object"' "$file" > /dev/null 2>&1; then
      base="$(cat "$file")"
    else
      ppl__note "remote cache was unreadable; starting a new one"
    fi
  fi
  tmp="$file.tmp.$$"
  printf '%s' "$base" | jq --arg u "$1" --arg v "$2" --argjson f "$3" \
    --arg p "$4" --argjson t "$5" \
    '.[$u] = {visibility: $v, isFork: $f,
              parentVisibility: (if $p == "" then null else $p end),
              checkedAt: $t}' > "$tmp" && mv "$tmp" "$file"
}

# ppl_first_push_marker check|set — "check" succeeds once a push from
# this repository has passed. Only removing the file by hand resets it.
ppl_first_push_marker() {
  local dir
  case "${1:-}" in
    check)
      dir="$(ppl_policy_path dir)" || return 1
      [ -f "$dir/first-push-ok" ] ;;
    set)
      dir="$(ppl__state_dir)" || return 1
      : > "$dir/first-push-ok" ;;
    *) return 2 ;;
  esac
}

# Once-markers record a passed check for a key (push URL + range) so a
# second layer can skip repeating it. File names are hashes, so the key
# never appears on disk in clear text.
ppl_once_set() {
  local dir
  dir="$(ppl__state_dir)" || return 1
  mkdir -p "$dir/once" || return 1
  ppl__now > "$dir/once/$(ppl__hash "$1")"
}

# ppl_once_fresh <key> <ttl-seconds>
ppl_once_fresh() {
  local dir file then now
  dir="$(ppl_policy_path dir)" || return 1
  file="$dir/once/$(ppl__hash "$1")"
  [ -f "$file" ] || return 1
  then="$(cat "$file")"
  now="$(ppl__now)"
  case "$then" in ''|*[!0-9]*) rm -f "$file"; return 1 ;; esac
  if [ $((now - then)) -ge 0 ] && [ $((now - then)) -lt "$2" ]; then
    return 0
  fi
  rm -f "$file"
  return 1
}

ppl__split_tabs() {
  local s="$1" tab
  tab="$(printf '\t')"
  PPL__F=()
  while :; do
    case "$s" in
      *"$tab"*)
        PPL__F[${#PPL__F[@]}]="${s%%"$tab"*}"
        s="${s#*"$tab"}" ;;
      *)
        PPL__F[${#PPL__F[@]}]="$s"
        break ;;
    esac
  done
}

# Loads allowlist.conf into PPL_AL_FILE, PPL_AL_CHECK, PPL_AL_FP,
# PPL_AL_DATE, PPL_AL_REASON. Malformed lines are reported by number
# and skipped; a missing file means an empty list.
ppl_allowlist_load() {
  local dir file line n=0 date_re='^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
  PPL_AL_FILE=()
  PPL_AL_CHECK=()
  PPL_AL_FP=()
  PPL_AL_DATE=()
  PPL_AL_REASON=()
  PPL_AL_LINE=()
  dir="$(ppl_policy_path dir)" || return 0
  file="$dir/allowlist.conf"
  [ -f "$file" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    case "$line" in ''|'#'*) continue ;; esac
    ppl__split_tabs "$line"
    if [ "${#PPL__F[@]}" -ne 5 ]; then
      ppl__note "allowlist line $n: expected 5 tab-separated fields; entry ignored"
      continue
    fi
    if [ -z "${PPL__F[0]}" ] || [ -z "${PPL__F[1]}" ] || [ -z "${PPL__F[2]}" ]; then
      ppl__note "allowlist line $n: file, check and fingerprint are required; entry ignored"
      continue
    fi
    if [ -z "${PPL__F[4]}" ]; then
      ppl__note "allowlist line $n: a reason is required; entry ignored"
      continue
    fi
    if ! [[ "${PPL__F[3]}" =~ $date_re ]]; then
      ppl__note "allowlist line $n: date must be YYYY-MM-DD; entry ignored"
      continue
    fi
    PPL_AL_FILE[${#PPL_AL_FILE[@]}]="${PPL__F[0]}"
    PPL_AL_CHECK[${#PPL_AL_CHECK[@]}]="${PPL__F[1]}"
    PPL_AL_FP[${#PPL_AL_FP[@]}]="${PPL__F[2]}"
    PPL_AL_DATE[${#PPL_AL_DATE[@]}]="${PPL__F[3]}"
    PPL_AL_REASON[${#PPL_AL_REASON[@]}]="${PPL__F[4]}"
    PPL_AL_LINE[${#PPL_AL_LINE[@]}]="$n"
  done < "$file"
  if [ "${#PPL_AL_FILE[@]}" -gt "$PPL_AL_CAP" ]; then
    ppl__report_allowlist_cap "$dir/allowlist.log"
  fi
  return 0
}

PPL_AL_CAP=50

# Past the cap the list keeps working; the oldest entry that has never
# suppressed anything (per allowlist.log) is named for removal.
ppl__report_allowlist_cap() {
  local log="$1" i key tab oldest_line="" oldest_date=""
  tab="$(printf '\t')"
  for ((i = 0; i < ${#PPL_AL_FILE[@]}; i++)); do
    key="${PPL_AL_FILE[i]}$tab${PPL_AL_CHECK[i]}$tab${PPL_AL_FP[i]}"
    if [ -f "$log" ] && grep -F -q -- "$key" "$log"; then
      continue
    fi
    if [ -z "$oldest_date" ] || [[ "${PPL_AL_DATE[i]}" < "$oldest_date" ]]; then
      oldest_date="${PPL_AL_DATE[i]}"
      oldest_line="${PPL_AL_LINE[i]}"
    fi
  done
  if [ -n "$oldest_line" ]; then
    ppl__note "allowlist: ${#PPL_AL_FILE[@]} entries, over the cap of $PPL_AL_CAP; line $oldest_line is the oldest unused entry and a candidate for removal"
  else
    ppl__note "allowlist: ${#PPL_AL_FILE[@]} entries, over the cap of $PPL_AL_CAP; every entry has been used"
  fi
}

# ppl_allowlist_check <file> <check> <fingerprint> — succeeds when an
# entry matches exactly; logs each suppression to allowlist.log.
ppl_allowlist_check() {
  local i dir
  [ "${#PPL_AL_FILE[@]}" -gt 0 ] || return 1
  for ((i = 0; i < ${#PPL_AL_FILE[@]}; i++)); do
    if [ "${PPL_AL_FILE[i]}" = "$1" ] && [ "${PPL_AL_CHECK[i]}" = "$2" ] \
        && [ "${PPL_AL_FP[i]}" = "$3" ]; then
      if dir="$(ppl__state_dir)"; then
        printf '%s\t%s\t%s\t%s\n' "$(date +%Y-%m-%d)" "$1" "$2" "$3" \
          >> "$dir/allowlist.log"
      fi
      ppl__note "allow-list line ${PPL_AL_LINE[i]} suppressed a $2 finding"
      return 0
    fi
  done
  return 1
}
