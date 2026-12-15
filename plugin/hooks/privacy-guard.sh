#!/usr/bin/env bash
# privacy-guard.sh — PreToolUse hook (matcher Bash).
#
# Checks agent-issued commits, pushes and publishing gh commands against
# the repository's privacy policy (lib/privacy-policy-lib.sh), and
# refuses commands that would switch the check off or go around it:
# --no-verify, a core.hooksPath change, a remote pointed at a URL the
# policy does not allow, gh api writes, and curl/wget to code-host APIs.
# Applies to every Bash call, subagents included.
#
# Best-effort layer: it reads the command text only, so it fails OPEN
# on its own internal errors (the installed git hooks are the layer
# that fails closed). It denies only on an actual finding. With no
# policy it allows everything.

set -u

trap '
  rc=$?
  if [ "$rc" -ne 0 ]; then
    printf "privacy-guard: internal error (exit %s); allowing\n" "$rc" >&2
    exit 0
  fi
' EXIT

PAYLOAD="$(cat)"

# Cheap exit before any parsing: only these commands can publish
# something or switch the check off.
case "$PAYLOAD" in
  *git*|*'gh '*|*curl*|*wget*) ;;
  *) exit 0 ;;
esac

command -v jq > /dev/null 2>&1 || exit 0
printf '%s' "$PAYLOAD" | jq -e . > /dev/null 2>&1 || exit 0
[ "$(printf '%s' "$PAYLOAD" | jq -r '.tool_name // ""')" = Bash ] || exit 0
COMMAND="$(printf '%s' "$PAYLOAD" | jq -r '.tool_input.command // ""')"
CWD="$(printf '%s' "$PAYLOAD" | jq -r '.cwd // ""')"
[ -n "$COMMAND" ] && [ -d "$CWD" ] || exit 0
cd "$CWD" || exit 0

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || exit 0
# shellcheck source=../lib/git-command-lib.sh
. "$HERE/../lib/git-command-lib.sh" || exit 0
# shellcheck source=../lib/privacy-policy-lib.sh
. "$HERE/../lib/privacy-policy-lib.sh" || exit 0

NL="$PPL__NL"
NOTE=""
DENY=""
STAGING_SEEN=0
HOOKNOTE_DONE=0
CUR=""
HOOKSTATE=""

# The first agent commit of each session carries the repo-start report
# (policy state, remote visibility and fork status, hook state).
session_report() {
  local sid dir
  sid="$(printf '%s' "$PAYLOAD" | jq -r '.session_id // ""')"
  case "$sid" in ''|*[!A-Za-z0-9._-]*) return 0 ;; esac
  dir="$(ppl__state_dir)/reported" || return 0
  [ -f "$dir/$sid" ] && return 0
  mkdir -p "$dir" && : > "$dir/$sid"
  NOTE="$NOTE$(ppl_report_repo_start 2> /dev/null)$NL"
}

deny() { DENY="$DENY- $1$NL"; }
note() { NOTE="$NOTE$1$NL"; }

# enter_repo <dir> — moves into <dir> and loads that repository's
# policy, branch and hook state. Fails (staying in <dir> when it
# exists) when <dir> is not a repository or has no policy.
enter_repo() {
  cd "$1" 2> /dev/null || return 1
  git rev-parse --git-dir > /dev/null 2>&1 || return 1
  ppl_read_policy 2> /dev/null || return 1
  CUR="$(git symbolic-ref --short -q HEAD 2> /dev/null)"
  HOOKSTATE="$(ppl_hook_state 2> /dev/null)"
  return 0
}

# Before a publishing command: say once when the repository's privacy
# hooks are not installed.
note_hook_state() {
  [ "$HOOKSTATE" = installed ] && return 0
  [ "$HOOKNOTE_DONE" = 1 ] && return 0
  HOOKNOTE_DONE=1
  note "privacy hooks: $HOOKSTATE — pushes from your own terminal are not checked. /embo:init installs them."
}

# run_check <label> <ppl function> [args...] — a refusal becomes a deny
# with the findings; report-only findings become a note; an internal
# error is allowed with a note (this layer fails open).
run_check() {
  local label="$1" out rc
  shift
  out="$("$@" 2> /dev/null)"
  rc=$?
  case $rc in
    0) [ -n "$out" ] && note "privacy check ($label), report only:$NL$out" ;;
    1) deny "$label:$NL$out" ;;
    *) note "privacy-guard: could not run the $label check (internal error); allowed. The git hooks, when installed, still check it." ;;
  esac
}

is_hookspath() {
  case "$(ppl__lower "$1")" in
    core.hookspath|core.hookspath=*) return 0 ;;
  esac
  return 1
}

# add_ref_args <remote> <source> <destination> — appends the range of
# commits a push of <source> to <destination> would send to PUSH_ARGS.
add_ref_args() {
  local tracking="refs/remotes/$1/$3"
  if git rev-parse --verify -q "$tracking" > /dev/null 2>&1; then
    PUSH_ARGS+=(--range "$tracking..$2")
  else
    PUSH_ARGS+=(--new "$2")
  fi
}

handle_commit() {
  local i a n=${#W[@]} amode=0 bundle ch
  local -a msgs=()
  for ((i = GI + 1; i < n; i++)); do
    a="${W[$i]}"
    case "$a" in
      -m|--message) msgs+=(--message "${W[$((i + 1))]:-}"); i=$((i + 1)) ;;
      --message=*) msgs+=(--message "${a#--message=}") ;;
      -F|--file)
        [ "${W[$((i + 1))]:-}" = - ] || msgs+=(--message-file "${W[$((i + 1))]:-}")
        i=$((i + 1)) ;;
      --file=*) msgs+=(--message-file "${a#--file=}") ;;
      -C|-c|-t|--author|--date|--template|--fixup|--squash|--trailer|--cleanup|--reuse-message|--reedit-message)
        i=$((i + 1)) ;;
      --all|--include|--only) amode=1 ;;
      --) amode=1; break ;;
      --*) ;;
      -*)
        bundle="${a#-}"
        while [ -n "$bundle" ]; do
          ch="${bundle:0:1}"
          bundle="${bundle:1}"
          case "$ch" in
            n) deny "git commit -n is --no-verify: it skips the privacy hooks. Run the commit without it." ;;
            a|i|o) amode=1 ;;
            m|F)
              if [ -z "$bundle" ]; then
                bundle="${W[$((i + 1))]:-}"
                i=$((i + 1))
              fi
              if [ "$ch" = m ]; then
                msgs+=(--message "$bundle")
              elif [ "$bundle" != - ]; then
                msgs+=(--message-file "$bundle")
              fi
              bundle="" ;;
            C|c|t)
              [ -z "$bundle" ] && i=$((i + 1))
              bundle="" ;;
          esac
        done ;;
      *) amode=1 ;;
    esac
  done
  note_hook_state
  session_report
  if [ "$HOOKSTATE" != installed ] && { [ "$STAGING_SEEN" = 1 ] || [ "$amode" = 1 ]; }; then
    deny "this commit stages files in the same call (git add/rm/mv before it, or -a/-i/-o/paths). Without the privacy hooks the check runs before that staging and would see the wrong files. Stage in a separate call first, then commit."
  else
    run_check "staged changes" ppl_check_commit
  fi
  if [ "${#msgs[@]}" -gt 0 ]; then
    run_check "commit message" ppl_check_text "${msgs[@]}"
  fi
}

handle_push() {
  local i kind value remote="" del=0 r t
  local -a refs=() flags=()
  PUSH_ARGS=()
  for ((i = GI + 1; i < ${#W[@]}; i++)); do
    case "${W[$i]}" in -n|--dry-run) return 0 ;; esac
  done
  while read -r kind value; do
    case "$kind" in
      remote) remote="$value" ;;
      flag) flags+=("$value"); [ "$value" = delete ] && del=1 ;;
      ref) refs+=("$value") ;;
    esac
  done < <(gcl_push_info "$1" "$CUR")
  [ -n "$remote" ] || remote="$(ppl_default_push_remote)"
  if [ "$del" = 0 ] && [ "${#refs[@]}" -gt 0 ]; then
    for r in "${refs[@]}"; do
      [ -n "${r%%:*}" ] || continue
      add_ref_args "$remote" "${r%%:*}" "${r#*:}"
    done
  fi
  if [ "${#flags[@]}" -gt 0 ]; then
    for value in "${flags[@]}"; do
      case "$value" in
        all|mirror)
          while IFS= read -r t; do
            [ -n "$t" ] && add_ref_args "$remote" "refs/heads/$t" "$t"
          done < <(git for-each-ref --format='%(refname:short)' refs/heads) ;;
      esac
      case "$value" in
        tags|mirror)
          while IFS= read -r t; do
            [ -n "$t" ] && PUSH_ARGS+=(--new "refs/tags/$t")
          done < <(git for-each-ref --format='%(refname:short)' refs/tags) ;;
      esac
    done
  fi
  note_hook_state
  if [ "${#PUSH_ARGS[@]}" -gt 0 ]; then
    run_check "push to $remote" ppl_check_push --remote "$remote" "${PUSH_ARGS[@]}"
  else
    run_check "push to $remote" ppl_check_push --remote "$remote"
  fi
}

handle_config() {
  local i a mentions=0 reading=0
  for ((i = GI + 1; i < ${#W[@]}; i++)); do
    a="${W[$i]}"
    is_hookspath "$a" && mentions=1
    case "$a" in
      --get|--get-all|--get-regexp|-l|--list|--show-origin|--show-scope|get|list) reading=1 ;;
    esac
  done
  if [ "$mentions" = 1 ] && [ "$reading" = 0 ]; then
    deny "changing core.hooksPath moves git away from the privacy hooks. Leave it as it is; /embo:init installs the hooks where git looks for them."
  fi
}

handle_remote() {
  local action="${W[$((GI + 1))]:-}" i a url resolved
  local -a pos=()
  case "$action" in add|set-url) ;; *) return 0 ;; esac
  [ "${#PPL_ALLOWED_REMOTES[@]}" -gt 0 ] || return 0
  for ((i = GI + 2; i < ${#W[@]}; i++)); do
    a="${W[$i]}"
    case "$a" in
      --delete) return 0 ;;
      -t|-m) i=$((i + 1)) ;;
      -*) ;;
      *) pos+=("$a") ;;
    esac
  done
  url="${pos[1]:-}"
  [ -n "$url" ] || return 0
  resolved="$(git ls-remote --get-url "$url" 2> /dev/null)" || resolved="$url"
  [ -n "$resolved" ] || resolved="$url"
  if ! ppl__remote_allowed "$resolved"; then
    deny "git remote $action would point a remote at a URL that is not on the policy's allowed-remotes list. Add the URL to allowed-remotes first if it is meant to receive pushes."
  fi
}

# handle_git <subcommand> — judged in the repository the command acts
# on: the session folder, moved by every `git -C <dir>` before the git
# subcommand. That repository's policy applies; with none, only the
# first-commit report runs.
handle_git() {
  local i target="$CWD" dir
  for ((i = CI + 1; i < GI; i++)); do
    if [ "${W[$i]}" = -C ]; then
      dir="${W[$((i + 1))]:-}"
      case "$dir" in
        /*) target="$dir" ;;
        "") ;;
        *) target="$target/$dir" ;;
      esac
    fi
  done
  if enter_repo "$target"; then
    handle_git_in_repo "$1"
  elif [ "${W[$GI]}" = commit ] && git rev-parse --git-dir > /dev/null 2>&1; then
    session_report
  fi
  cd "$CWD" || true
}

handle_git_in_repo() {
  local i
  for ((i = CI + 1; i < GI; i++)); do
    if [ "${W[$i]}" = -c ] && is_hookspath "${W[$((i + 1))]:-}"; then
      deny "git -c core.hooksPath=... switches the privacy hooks off for that command. Run it without that option."
    fi
  done
  for ((i = GI + 1; i < ${#W[@]}; i++)); do
    if [ "${W[$i]}" = --no-verify ]; then
      deny "--no-verify skips the privacy hooks. Run the command without it; if a hook refuses, fix the finding or allow-list it."
      break
    fi
  done
  case "${W[$GI]}" in
    add|rm|mv|stage) STAGING_SEEN=1 ;;
    commit) handle_commit ;;
    push) handle_push "$1" ;;
    config) handle_config ;;
    remote) handle_remote ;;
  esac
}

# Collects gh text options into GH_MSGS for the content check.
gh_collect_messages() {
  local i a
  GH_MSGS=()
  for ((i = CI + 3; i < ${#W[@]}; i++)); do
    a="${W[$i]}"
    case "$a" in
      -t|--title|--subject|-b|--body|-n|--notes)
        GH_MSGS+=(--message "${W[$((i + 1))]:-}"); i=$((i + 1)) ;;
      --title=*|--subject=*|--body=*|--notes=*) GH_MSGS+=(--message "${a#*=}") ;;
      -F|--body-file|--notes-file)
        [ "${W[$((i + 1))]:-}" = - ] || GH_MSGS+=(--message-file "${W[$((i + 1))]:-}")
        i=$((i + 1)) ;;
      --body-file=*|--notes-file=*) GH_MSGS+=(--message-file "${a#*=}") ;;
    esac
  done
}

gh_text_check() {
  gh_collect_messages
  if [ "${#GH_MSGS[@]}" -gt 0 ]; then
    run_check "$1" ppl_check_text "${GH_MSGS[@]}"
  fi
}

# gh pr create pushes the current branch when the remote lacks it, so
# the branch push and the title/body are checked together.
gh_pr_create() {
  local remote
  gh_collect_messages
  note_hook_state
  if [ -z "$CUR" ]; then
    [ "${#GH_MSGS[@]}" -gt 0 ] && run_check "pull request text" ppl_check_text "${GH_MSGS[@]}"
    return 0
  fi
  remote="$(ppl_default_push_remote)"
  PUSH_ARGS=()
  add_ref_args "$remote" HEAD "$CUR"
  if [ "${#GH_MSGS[@]}" -gt 0 ]; then
    run_check "pull request" ppl_check_push --remote "$remote" "${PUSH_ARGS[@]}" "${GH_MSGS[@]}"
  else
    run_check "pull request" ppl_check_push --remote "$remote" "${PUSH_ARGS[@]}"
  fi
}

gh_repo_create() {
  local i
  for ((i = CI + 3; i < ${#W[@]}; i++)); do
    if [ "${W[$i]}" = --push ]; then
      deny "gh repo create --push publishes to a new remote that is not on the policy's allowed-remotes list yet. Create the repository without --push, add its URL to allowed-remotes, then push."
      return 0
    fi
  done
}

gh_api() {
  local i a v method="" fields=0 graphql=0 mutation=0
  for ((i = CI + 2; i < ${#W[@]}; i++)); do
    a="${W[$i]}"
    v=""
    case "$a" in
      -X|--method) method="${W[$((i + 1))]:-}"; i=$((i + 1)) ;;
      -X*) method="${a#-X}" ;;
      --method=*) method="${a#--method=}" ;;
      -f|-F|--field|--raw-field) fields=1; v="${W[$((i + 1))]:-}"; i=$((i + 1)) ;;
      --field=*|--raw-field=*) fields=1; v="${a#*=}" ;;
      --input) fields=1; i=$((i + 1)) ;;
      graphql) graphql=1 ;;
    esac
    case "$(ppl__lower "$v")" in *mutation*) mutation=1 ;; esac
  done
  method="$(printf '%s' "$method" | tr '[:lower:]' '[:upper:]')"
  if [ "$graphql" = 1 ]; then
    [ "$mutation" = 1 ] && deny "gh api graphql with a mutation writes to the host outside every git check. Use the git or gh command the privacy check covers."
    return 0
  fi
  if [ -n "$method" ]; then
    [ "$method" = GET ] || deny "gh api -X $method writes to the host outside every git check. Only read-only (GET) calls are allowed."
  elif [ "$fields" = 1 ]; then
    deny "gh api with -f/-F/--input sends a POST, which writes to the host outside every git check. Add -X GET for a read, or use the git or gh command the privacy check covers."
  fi
}

handle_gh() {
  case "${W[$((CI + 1))]:-} ${W[$((CI + 2))]:-}" in
    "pr create") gh_pr_create ;;
    "pr merge") note_hook_state; gh_text_check "pull request merge text" ;;
    "release create") note_hook_state; gh_text_check "release text" ;;
    "repo create") gh_repo_create ;;
    api\ *) gh_api ;;
  esac
}

handle_http() {
  local i
  for ((i = CI + 1; i < ${#W[@]}; i++)); do
    case "${W[$i]}" in
      *api.github.com*|*uploads.github.com*|*gitlab.com/api/*|*api.bitbucket.org*)
        deny "${W[$CI]##*/} to a code host's API can publish content outside every git check. Use the git or gh command the privacy check covers (gh api for read-only calls)."
        return 0 ;;
    esac
  done
}

handle_sub() {
  local -a W
  local CI GI
  _gcl_load "$1"
  _gcl_cmd_start || return 0
  case "${W[$CI]##*/}" in
    git) _gcl_git_locate && handle_git "$1" ;;
    gh) enter_repo "$CWD" && handle_gh; cd "$CWD" || true ;;
    curl|wget) enter_repo "$CWD" && handle_http; cd "$CWD" || true ;;
  esac
}

while IFS= read -r SUB; do
  [ -n "$SUB" ] && handle_sub "$SUB"
done <<EOF
$(gcl_split "$COMMAND")
EOF

if [ -n "$DENY" ]; then
  ppl_emit_deny "privacy-guard refused this command:$NL$DENY${NOTE:+$NL$NOTE}"
  exit 0
fi
[ -n "$NOTE" ] && ppl_emit_context "$NOTE"
exit 0
