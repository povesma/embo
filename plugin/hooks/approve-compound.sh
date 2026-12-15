#!/usr/bin/env bash
# approve-compound.sh — PreToolUse hook (matcher: Bash).
# Auto-approves a Bash command when every normalized subcommand already
# matches the user's merged permissions.allow and none matches deny.
# Otherwise stays silent (fall through to the normal prompt).
# Stateless. Bash + jq only. Fails open.
# See: tasks/027-COMPOUND-CMD-APPROVAL-HOOK/

# --- is_unsafe <command> -> "bail" | "ok" ---
# "bail" when the command contains a construct the Bash+jq normalizer
# cannot safely analyze (command/process substitution, heredoc).
is_unsafe() {
  local cmd="$1"
  case "$cmd" in
    *'$('*|*'`'*|*'<('*|*'<<'*) echo "bail" ;;
    *) echo "ok" ;;
  esac
}

# --- split_subcommands <command> -> one trimmed subcommand per line ---
# Splits on && || ; | |& & and newlines.
split_subcommands() {
  local cmd="$1"
  printf '%s' "$cmd" \
    | sed -E 's/\|&/\n/g; s/&&/\n/g; s/\|\|/\n/g; s/[;|&]/\n/g' \
    | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' \
    | grep -v '^$'
}

# --- strip_redirects <command> -> command with I/O redirections removed ---
# Removes redirect operators and their targets so a later split on shell
# separators does not break on the `&` inside `2>&1`. Operates on the
# whole command before splitting.
strip_redirects() {
  printf '%s' "$1" | sed -E \
    -e 's/[[:space:]]*[0-9]*>&[0-9]+//g' \
    -e 's/[[:space:]]*&>[[:space:]]*[^[:space:]|&;]+//g' \
    -e 's/[[:space:]]*[0-9]*>>?[[:space:]]*[^[:space:]|&;]+//g' \
    -e 's/[[:space:]]*<[[:space:]]*[^[:space:]|&;]+//g'
}

# --- strip_redundant_tail <command> -> command with reflexive tail removed ---
# Removes a trailing `; echo "exit=$?"` / `; echo exit=$?` and/or a
# trailing `; cat <file>` when <file> equals the redirect target of a
# `>`/`>>` in the command head. Leaves the command unchanged otherwise.
# The exit code is returned natively; the cat-back re-floods context.
strip_redundant_tail() {
  local cmd="$1" target seg head rest changed=1

  # Capture the first redirect target (`> file` or `>> file`). If none,
  # there is no captured file, so a trailing cat is not a redundant
  # read-back — leave the command alone.
  target="$(printf '%s' "$cmd" | sed -nE 's/.*[^0-9]>>?[[:space:]]*([^[:space:];|&]+).*/\1/p')"

  while [ "$changed" = "1" ]; do
    changed=0
    # Last `;`-separated segment and the head before it.
    case "$cmd" in
      *\;*)
        seg="${cmd##*;}"
        head="${cmd%;*}"
        ;;
      *) break ;;
    esac
    # Trim surrounding whitespace from the candidate segment.
    seg="$(printf '%s' "$seg" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"

    # Strip a reflexive exit-code echo.
    case "$seg" in
      'echo "exit=$?"'|"echo 'exit=\$?'"|'echo exit=$?'|'echo "exit=${?}"'|'echo $?'|'echo "$?"')
        cmd="$(printf '%s' "$head" | sed -E 's/[[:space:]]+$//')"
        changed=1
        continue
        ;;
    esac

    # Strip a cat of the captured redirect target.
    if [ -n "$target" ]; then
      case "$seg" in
        "cat $target")
          cmd="$(printf '%s' "$head" | sed -E 's/[[:space:]]+$//')"
          changed=1
          continue
          ;;
      esac
    fi
  done

  printf '%s' "$cmd"
}

# --- normalize_subcommand <subcommand> -> bare cmd+args ---
# Strips trailing I/O redirections, a leading `env` wrapper (with its
# flags), leading env-var assignments, and leading process wrappers.
# Leaves the bare command and its arguments.
normalize_subcommand() {
  local s="$1"
  # Drop redirections and everything after the first redirect operator.
  s="$(strip_redirects "$s")"
  s="$(printf '%s' "$s" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
  # Strip a leading `env` wrapper and its flags (-i, -u NAME, --, ...);
  # assignments after it are handled by the loop below. Bare `env`
  # normalizes to empty -> caller falls through.
  case "$s" in
    env)
      s="" ;;
    env\ *)
      s="$(printf '%s' "$s" | sed -E 's/^env[[:space:]]+//')"
      while true; do
        case "$s" in
          --)      s=""; break ;;
          --\ *)   s="$(printf '%s' "$s" | sed -E 's/^--[[:space:]]+//')"; break ;;
          -u|-u\ *) s="$(printf '%s' "$s" | sed -E 's/^-u([[:space:]]+[^[:space:]]+)?[[:space:]]*//')" ;;
          -*\ *)   s="$(printf '%s' "$s" | sed -E 's/^-[^[:space:]]+[[:space:]]+//')" ;;
          -*)      s=""; break ;;
          *)       break ;;
        esac
      done
      ;;
  esac
  # Strip leading env-var assignments (WORD=val ...).
  while printf '%s' "$s" | grep -qE '^[A-Za-z_][A-Za-z0-9_]*='; do
    s="$(printf '%s' "$s" | sed -E 's/^[A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*([[:space:]]+|$)//')"
  done
  # Strip a single leading process wrapper (and its args for timeout).
  case "$s" in
    timeout\ *) s="$(printf '%s' "$s" | sed -E 's/^timeout[[:space:]]+[^[:space:]]+[[:space:]]+//')" ;;
    time\ *)    s="${s#time }" ;;
    nice\ *)    s="$(printf '%s' "$s" | sed -E 's/^nice([[:space:]]+-[^[:space:]]+)*[[:space:]]+//')" ;;
    nohup\ *)   s="${s#nohup }" ;;
    stdbuf\ *)  s="$(printf '%s' "$s" | sed -E 's/^stdbuf([[:space:]]+-[^[:space:]]+)*[[:space:]]+//')" ;;
  esac
  printf '%s' "$s" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//'
}

# --- matches_rule <subcommand> <rule> -> "yes" | "no" ---
# Supports rule forms: Bash(cmd), Bash(cmd *), Bash(cmd:*).
matches_rule() {
  local sub="$1" rule="$2" inner
  case "$rule" in
    'Bash('*')') inner="${rule#Bash(}"; inner="${inner%)}" ;;
    *) echo "no"; return ;;
  esac
  case "$inner" in
    *':*')
      local pfx="${inner%:*}"
      case "$sub" in
        "$pfx"|"$pfx "*) echo "yes"; return ;;
      esac
      ;;
    *' *')
      local pfx="${inner% *}"
      case "$sub" in
        "$pfx"|"$pfx "*) echo "yes"; return ;;
      esac
      ;;
    *)
      [ "$sub" = "$inner" ] && { echo "yes"; return; }
      ;;
  esac
  echo "no"
}

# --- load_rules <allow|deny> <project_dir> -> rules, one per line ---
# Merges the kind across the 4 settings layers (HOME + project, each
# settings.json and settings.local.json). Missing files are skipped.
load_rules() {
  local kind="$1" proj="$2" f
  local files=(
    "$HOME/.claude/settings.json"
    "$HOME/.claude/settings.local.json"
    "$proj/.claude/settings.json"
    "$proj/.claude/settings.local.json"
  )
  for f in "${files[@]}"; do
    [ -f "$f" ] || continue
    jq -r --arg k "$kind" '.permissions[$k] // [] | .[]' "$f" 2>/dev/null || true
  done
}

# --- is_own_readonly <raw command> -> yes | no ---
# In auto mode, rewriting one call voids the review of any unapproved
# call beside it, so /embo:start's read-only commands are approved here.
# Matches the raw command whole: a redirect or env prefix must not pass.
is_own_readonly() {
  local re='^(embo-privacy report|embo-next rank( --session [A-Za-z0-9-]+)?( [0-9]+)*)$'
  [[ "$1" =~ $re ]] && echo "yes" || echo "no"
}

# --- decide <command> <project_dir> -> allow | deny | fallthrough ---
decide() {
  local cmd="$1" proj="$2"
  [ -z "$cmd" ] && { echo "fallthrough"; return; }
  [ "$(is_unsafe "$cmd")" = "bail" ] && { echo "fallthrough"; return; }

  local allow deny subs sub norm matched stripped
  allow="$(load_rules allow "$proj")"
  deny="$(load_rules deny "$proj")"
  stripped="$(strip_redirects "$cmd")"
  subs="$(split_subcommands "$stripped")"

  while IFS= read -r sub; do
    [ -z "$sub" ] && continue
    norm="$(normalize_subcommand "$sub")"
    [ -z "$norm" ] && { echo "fallthrough"; return; }
    # Deny wins.
    while IFS= read -r rule; do
      [ -z "$rule" ] && continue
      [ "$(matches_rule "$norm" "$rule")" = "yes" ] && { echo "deny"; return; }
    done <<< "$deny"
    [ "$(is_own_readonly "$cmd")" = "yes" ] && continue
    # Must match an allow rule.
    matched="no"
    while IFS= read -r rule; do
      [ -z "$rule" ] && continue
      [ "$(matches_rule "$norm" "$rule")" = "yes" ] && { matched="yes"; break; }
    done <<< "$allow"
    [ "$matched" = "yes" ] || { echo "fallthrough"; return; }
  done <<< "$subs"

  echo "allow"
}

# --- shape guard (task 027 FR-8) ---
# Shapes that stop for the user's approval are refused back to the model
# with a rewrite hint: the avoid-approval prose rule did not hold.

guard_msg() { # <shape> <how>
  printf 'embo shape guard: %s would stop for the user'"'"'s approval. Rewrite it: %s. If this shape is truly required, ask the user to run it with "! <command>".' "$1" "$2"
}

# --- read_block_on <project_dir> -> yes | no ---
read_block_on() {
  local proj="$1" f
  for f in "$HOME/.claude/settings.json" "$HOME/.claude/settings.local.json" \
           "$proj/.claude/settings.json" "$proj/.claude/settings.local.json"; do
    [ -f "$f" ] || continue
    jq -e '.permissions.blockReadsOutsideWorkingDirectories == true' "$f" >/dev/null 2>&1 \
      && { echo "yes"; return; }
  done
  echo "no"
}

# --- mask_cmd <command> <all|dq> -> command with quoted/escaped regions
# replaced by 'X', same length per escape pair, so only shell-significant
# characters survive at their original substring positions.
# mode=all: blank content inside BOTH single and double quotes (process
# substitution `<(` `>(` and heredoc `<<` never apply inside any quote).
# mode=dq: blank content inside single quotes only; real `$`/backtick
# characters inside double quotes survive (they do expand there) — but an
# ESCAPED character, in bare text or inside double quotes, is always
# neutralized (backslash makes it literal), so `\$(` never matches.
mask_cmd() {
  local s="$1" mode="$2" i=0 len c out="" st=bare
  len=${#s}
  while [ "$i" -lt "$len" ]; do
    c="${s:i:1}"
    case "$st" in
      bare)
        case "$c" in
          '\') out+="XX"; i=$((i + 1)) ;;
          "'") st=sq; out+="X" ;;
          '"') [ "$mode" = all ] && st=dqb || st=dqk; out+="X" ;;
          *) out+="$c" ;;
        esac ;;
      sq)
        case "$c" in
          "'") st=bare; out+="X" ;;
          *) out+="X" ;;
        esac ;;
      dqb) # double-quoted, blanked (mode=all)
        case "$c" in
          '"') st=bare; out+="X" ;;
          '\') out+="XX"; i=$((i + 1)) ;;
          *) out+="X" ;;
        esac ;;
      dqk) # double-quoted, kept (mode=dq): real chars survive
        case "$c" in
          '"') st=bare; out+="X" ;;
          '\') out+="XX"; i=$((i + 1)) ;;
          *) out+="$c" ;;
        esac ;;
    esac
    i=$((i + 1))
  done
  printf '%s' "$out"
}

# --- cmd_words <command> -> two lines per token: "<was_quoted>" then
# "<token>" ---
# A quote-aware word splitter: whitespace outside any quote ends a token;
# a backslash escapes the next character (bare context) or one of
# `"` `\` `$` `` ` `` (double-quote context, else the backslash is
# literal); single/double quote characters are removed from the token.
# was_quoted is 1 if any part of the token was single- or double-quoted
# (callers should not treat such a token as a filesystem path — a quoted
# fragment is content, not a shell-interpreted word). Two lines per token
# (not one line with a control-byte field separator) because `IFS=$'\x01'`
# does not reliably split fields under bash 3.2 (macOS's shipped bash).
cmd_words() {
  local s="$1" i=0 len c tok="" quoted=0 started=0 st=bare nc
  len=${#s}
  while [ "$i" -lt "$len" ]; do
    c="${s:i:1}"
    case "$st" in
      bare)
        case "$c" in
          [[:space:]])
            [ "$started" = 1 ] && printf '%s\n%s\n' "$quoted" "$tok"
            tok=""; started=0; quoted=0 ;;
          '\') nc="${s:i+1:1}"; tok+="$nc"; started=1; i=$((i + 1)) ;;
          "'") st=sq; started=1 ;;
          '"') st=dq; started=1 ;;
          *) tok+="$c"; started=1 ;;
        esac ;;
      sq)
        case "$c" in
          "'") st=bare; quoted=1 ;;
          *) tok+="$c" ;;
        esac ;;
      dq)
        case "$c" in
          '"') st=bare; quoted=1 ;;
          '\')
            nc="${s:i+1:1}"
            case "$nc" in
              '"'|'\'|'$'|'`') tok+="$nc"; i=$((i + 1)) ;;
              *) tok+="$c" ;;
            esac ;;
          *) tok+="$c" ;;
        esac ;;
    esac
    i=$((i + 1))
  done
  [ "$started" = 1 ] && printf '%s\n%s\n' "$quoted" "$tok"
}

# --- shape_reason <command> <project_dir> -> "<parse|read-block> <message>" or nothing ---
split_unquoted() {
  # Like split_subcommands, but a ; | & or newline inside quotes or after
  # a backslash is text, not a separator. mask_cmd keeps the length, so
  # its positions index the original command.
  local s="$1" masked i=0 len c out=""
  masked="$(mask_cmd "$s" all)"
  len=${#s}
  while [ "$i" -lt "$len" ]; do
    c="${masked:i:1}"
    case "$c" in
      ';'|'|'|'&'|$'\n') out+=$'\n' ;;
      *) out+="${s:i:1}" ;;
    esac
    i=$((i + 1))
  done
  printf '%s' "$out" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' | grep -v '^$'
}

shape_reason() {
  local cmd="$1" sub first name subs stripped
  local masked

  masked="$(mask_cmd "$cmd" all)"
  case "$masked" in
    *'<('*|*'>('*|*'<<'*)
      echo "parse $(guard_msg "command substitution, process substitution or a heredoc" \
        "run the inner command as its own call and paste its output as literal text, or write the input to a file under tmp/ and pass the path")"
      return ;;
  esac
  masked="$(mask_cmd "$cmd" dq)"
  case "$masked" in
    *'$('*|*'`'*)
      echo "parse $(guard_msg "command substitution, process substitution or a heredoc" \
        "run the inner command as its own call and paste its output as literal text, or write the input to a file under tmp/ and pass the path")"
      return ;;
  esac

  stripped="$(strip_redirects "$cmd")"
  subs="$(split_unquoted "$stripped")"
  while IFS= read -r sub; do
    case "$sub" in
      'bash -c'*|'sh -c'*|'zsh -c'*|eval|'eval '*)
        echo "parse $(guard_msg "a nested shell (bash -c / sh -c / eval)" \
          "run the inner command directly as its own call; to test a shell function, use or extend the project's test suite")"
        return ;;
      'while '*|'until '*|'for '*|'select '*)
        echo "parse $(guard_msg "a shell loop (while / until / for / select)" \
          "run one plain check per call, with a time limit on any network call, and repeat the call if needed; for a longer wait, use a repo script that prints its progress")"
        return ;;
    esac
    first="${sub%% *}"
    case "$first" in
      *=*)
        name="${first%%=*}"
        case "$name" in
          ''|[0-9]*|*[!A-Za-z0-9_]*) ;;
          *) echo "read-block $(guard_msg "an environment-variable prefix ($name=...)" \
               "drop the prefix; if the program needs the setting, use a flag, or a test suite that sets it internally")"
             return ;;
        esac ;;
    esac
  done <<< "$subs"

  # Redirects were stripped, so a /dev/null left here is a command argument.
  local qtok qflag
  while IFS= read -r qflag && IFS= read -r qtok; do
    [ "$qtok" = /dev/null ] || continue
    echo "read-block $(guard_msg "/dev/null as a command argument" \
      "drop the output option and let the output print (the capture wrapper keeps it), or write it to a file under tmp/")"
    return
  done < <(cmd_words "$stripped")

  # No path check: a path outside the project is not refused. Claude
  # Code's own permission flow decides it — the command runs when an
  # allow rule covers it, otherwise the user answers its dialog. A
  # refusal here could not be approved by anyone, and it misjudged
  # worktrees, /add-dir folders and paths inside remote containers.
}

# --- 028 capture wrapper integration ---

# The command the rewrite invokes. Defaults to the bundled wrapper path;
# overridable in tests. The re-entrancy guard and the allow-rule both key
# off the stable `embo-capture.sh` token in this string.
#
# Resolution: a plugin install exposes ${CLAUDE_PLUGIN_ROOT}; a manual
# install does not, so fall back under $HOME/.claude. $HOME is used (not
# a literal ~) so it expands here, inside the parameter expansion.
default_capture_cmd() {
  printf '%s/hooks/embo-capture.sh' "${CLAUDE_PLUGIN_ROOT:-$HOME/.claude}"
}
EMBO_CAPTURE_CMD="${EMBO_CAPTURE_CMD:-$(default_capture_cmd)}"

# Heads whose output is interactive or streaming: wrapping would buffer
# (hang) or hide live output. Left unwrapped. Extend as needed.
CAPTURE_NOWRAP_HEADS="ssh sftp scp telnet vim vi nano emacs less more man \
top htop watch tail-f ftp mysql psql redis-cli sqlite3 python python3 node \
irb pry bash sh zsh fish docker-attach kubectl-exec npm-run-dev yarn-dev \
sudo"

# has_redirect <command> -> "yes" | "no"  (any >, >>, &>, < redirect)
has_redirect() {
  case "$1" in
    *'>'*|*'<'*) echo "yes" ;;
    *) echo "no" ;;
  esac
}

# is_interactive_head <normalized-subcommand> -> "yes" | "no"
is_interactive_head() {
  local head; head="$(printf '%s' "$1" | awk '{print $1}')"
  # `tail -f` is the streaming case; treat any tail with -f specially.
  case "$1" in
    tail\ *-f*|*' -f '*tail*) echo "yes"; return ;;
  esac
  case " $CAPTURE_NOWRAP_HEADS " in
    *" $head "*) echo "yes"; return ;;
  esac
  echo "no"
}

# should_wrap <command> -> "yes" | "no"
# Wrap an allowed command (simple OR compound: && || ; |) for output
# capture UNLESS:
#  - it is already an embo-capture call (re-entrancy guard, FIRST),
#  - it already redirects (model owns its output target),
#  - it contains an unsafe construct,
#  - it is backgrounded (trailing &): async capture is undefined,
#  - any segment's head is interactive/streaming: wrapping buffers
#    output, which would hang that segment.
should_wrap() {
  local cmd="$1"
  case "$cmd" in
    *embo-capture.sh\ *) echo "no"; return ;;      # re-entrancy guard
  esac
  [ "$(has_redirect "$cmd")" = "yes" ] && { echo "no"; return; }
  [ "$(is_unsafe "$cmd")" = "bail" ] && { echo "no"; return; }
  # backgrounding & in ANY position, and dangling trailing operators
  # (checked on the raw string — the split below eats & as a
  # separator). Redirects are excluded above, so the only legitimate
  # & forms left are && and |&; remove those, any survivor & is a
  # backgrounding job.
  local t; t="$(printf '%s' "$cmd" | sed -E 's/[[:space:]]+$//')"
  case "$t" in
    *'&&'|*'||'|*'|') echo "no"; return ;;   # dangling operator
  esac
  case "$(printf '%s' "$t" | sed -E 's/&&|\|&//g')" in
    *'&'*) echo "no"; return ;;              # backgrounding &
  esac
  local seg
  while IFS= read -r seg; do
    [ -z "$seg" ] && continue
    [ "$(is_interactive_head "$(normalize_subcommand "$seg")")" = "yes" ] \
      && { echo "no"; return; }
  done <<< "$(split_subcommands "$cmd")"
  echo "yes"
}

# wrap_command <command> -> <wrapper> --b64 <base64-of-command>
wrap_command() {
  printf '%s --b64 %s' "$EMBO_CAPTURE_CMD" \
    "$(printf '%s' "$1" | base64 | tr -d '\n')"
}

# --- 030 filter-triggered capture: detection ---

# Trailing pipeline segments with these heads are pure output filters;
# a filter signals "more output exists than is wanted inline".
FILTER_HEADS="head tail grep sed awk cut wc sort uniq jq tr column"

# Upstream heads producing unbounded output that rely on the consumer
# to terminate them (SIGPIPE); decomposition would hang or run long.
CAPTURE_STREAM_HEADS="yes watch"

# is_filter_segment <segment> -> "yes" | "no"
# Filter head, minus per-head opt-outs: follow modes (tail -f), quiet
# early-exit (grep -q), in-place side effects (sed -i). Opt-out
# matching is deliberately broad on dash tokens — over-excluding is
# fail-safe (command simply runs unwrapped).
is_filter_segment() {
  local norm head tok
  norm="$(normalize_subcommand "$1")"
  head="${norm%% *}"
  case " $FILTER_HEADS " in
    *" $head "*) ;;
    *) echo "no"; return ;;
  esac
  for tok in $norm; do
    case "$tok" in -*) ;; *) continue ;; esac
    case "$head" in
      tail) case "$tok" in *f*|*F*) echo "no"; return ;; esac ;;
      grep) case "$tok" in *q*) echo "no"; return ;; esac ;;
      sed)  case "$tok" in *i*) echo "no"; return ;; esac ;;
    esac
  done
  echo "yes"
}

# split_filter_tail <command> -> two lines (upstream, filter chain
# re-joined with " | ") on detection; no output otherwise. Pure
# pipelines only; every ambiguity falls back to no-detection.
split_filter_tail() {
  local cmd="$1"
  case "$cmd" in
    *embo-capture.sh\ *) return ;;     # re-entrancy guard
    *'&'*|*';'*) return ;;             # compounds, |&, backgrounding
  esac
  case "$cmd" in *'|'*) ;; *) return ;; esac
  [ "$(has_redirect "$cmd")" = "yes" ] && return
  [ "$(is_unsafe "$cmd")" = "bail" ] && return

  local segs=() seg trimmed q
  while IFS= read -r seg; do
    trimmed="$(printf '%s' "$seg" | sed -E 's/^[[:space:]]+|[[:space:]]+$//g')"
    [ -z "$trimmed" ] && return        # || or stray pipe: malformed
    # odd quote count in a segment = a quoted | was mis-split: bail
    q="$(printf '%s' "$trimmed" | tr -cd '"' | wc -c | tr -d ' ')"
    case "$q" in *[13579]) return ;; esac
    q="$(printf '%s' "$trimmed" | tr -cd "'" | wc -c | tr -d ' ')"
    case "$q" in *[13579]) return ;; esac
    segs+=("$trimmed")
  done <<< "$(printf '%s' "$cmd" | tr '|' '\n')"
  [ "${#segs[@]}" -lt 2 ] && return

  local i=$(( ${#segs[@]} - 1 ))
  while [ "$i" -ge 0 ] && \
        [ "$(is_filter_segment "${segs[$i]}")" = "yes" ]; do
    i=$((i - 1))
  done
  [ "$i" -lt 0 ] && return                      # all-filter: no upstream
  [ "$i" -eq $(( ${#segs[@]} - 1 )) ] && return # no filter tail

  local j upstream="" filter="" norm head tok
  for (( j = 0; j <= i; j++ )); do
    norm="$(normalize_subcommand "${segs[$j]}")"
    [ -z "$norm" ] && return
    [ "$(is_interactive_head "$norm")" = "yes" ] && return
    head="${norm%% *}"
    case " $CAPTURE_STREAM_HEADS " in *" $head "*) return ;; esac
    case "$head" in
      tail|journalctl)
        for tok in $norm; do
          case "$tok" in -*[fF]*|--follow*) return ;; esac
        done ;;
    esac
    [ -z "$upstream" ] && upstream="${segs[$j]}" \
      || upstream="$upstream | ${segs[$j]}"
  done
  for (( j = i + 1; j < ${#segs[@]}; j++ )); do
    [ -z "$filter" ] && filter="${segs[$j]}" \
      || filter="$filter | ${segs[$j]}"
  done
  printf '%s\n%s\n' "$upstream" "$filter"
}

# wrap_filter_command <upstream> <filter-chain> -> wrapper invocation
wrap_filter_command() {
  printf '%s --filter-b64 %s --b64 %s' "$EMBO_CAPTURE_CMD" \
    "$(printf '%s' "$2" | base64 | tr -d '\n')" \
    "$(printf '%s' "$1" | base64 | tr -d '\n')"
}

# final_command <command> -> the command main emits for an allowed
# call: filter decomposition first, else whole-command wrap, else
# unchanged. Authorization is decide()'s job — this only picks the
# execution shape.
final_command() {
  local cmd="$1" det
  det="$(split_filter_tail "$cmd")"
  if [ -n "$det" ]; then
    wrap_filter_command "$(printf '%s\n' "$det" | sed -n 1p)" \
      "$(printf '%s\n' "$det" | sed -n 2p)"
    return
  fi
  if [ "$(should_wrap "$cmd")" = "yes" ]; then
    wrap_command "$cmd"
    return
  fi
  printf '%s' "$cmd"
}

# --- Main (only when executed directly, not when sourced by tests) ---
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  set -uo pipefail
  trap 'exit 0' ERR

  INPUT="$(cat)"
  TOOL="$(printf '%s' "$INPUT" | jq -r '.tool_name // empty' 2>/dev/null)" || exit 0
  [ "$TOOL" = "Bash" ] || exit 0
  CMD="$(printf '%s' "$INPUT" | jq -r '.tool_input.command // empty' 2>/dev/null)" || exit 0
  [ -n "$CMD" ] || exit 0
  PROJ="$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null)" || exit 0
  [ -n "$PROJ" ] || PROJ="$PWD"

  # Re-entrancy guard FIRST: never touch an already-wrapped command.
  case "$CMD" in
    *embo-capture.sh\ *) exit 0 ;;
  esac

  STRIPPED="$(strip_redundant_tail "$CMD")"
  DECISION="$(decide "$STRIPPED" "$PROJ")"
  if [ "$DECISION" != "deny" ] && [ "${EMBO_SHAPE_GUARD_DISABLED:-}" != "1" ]; then
    SHAPE="$(shape_reason "$STRIPPED" "$PROJ")"
    if [ -n "$SHAPE" ]; then
      # Read block on: Claude Code asks even after an allow, so refuse on
      # both paths. Off: only an unparseable shape on the fallthrough path.
      if [ "$(read_block_on "$PROJ")" = "yes" ] \
         || { [ "${SHAPE%% *}" = "parse" ] && [ "$DECISION" = "fallthrough" ]; }; then
        DECISION="shape"; REASON="${SHAPE#* }"
      fi
    fi
  fi

  case "$DECISION" in
    shape)
      jq -n --arg r "$REASON" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
      ;;
    allow)
      # Order: tail already stripped; now pick the execution shape for
      # the survivor: filter decomposition, whole-command wrap, or
      # unchanged (final_command applies all eligibility rules).
      FINAL="$(final_command "$STRIPPED")"
      if [ "$FINAL" != "$CMD" ]; then
        jq -n --arg c "$FINAL" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"allow",updatedInput:{command:$c}}}'
      else
        jq -n '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"allow"}}'
      fi
      ;;
    deny)
      jq -n '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:"a subcommand matches a deny rule"}}'
      ;;
    *)
      : # fall through: no output, normal prompt
      ;;
  esac

  exit 0
fi
