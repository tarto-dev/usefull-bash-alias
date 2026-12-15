#!/usr/bin/env bash
# Mantis tickets from the terminal (MantisBT REST API). Aliases in mantis.zsh; bash 3.2 compatible.
# mantis-release.sh sources it for its functions.
. "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

# Ticket text is written by outside people: every string printed goes through clean (drops terminal
# control characters, keeps tab and newline) or line (clean, on one line).
MANTIS_JQ='
def clean: (. // "") | tostring | explode | map(select(. == 9 or . == 10 or (. >= 32 and . < 127) or . > 159)) | implode;
def line: clean | gsub("\\s+"; " ");
def title: (.label // .name) | line;
def lower: explode | map(if (. >= 65 and . <= 90) or (. >= 192 and . <= 222 and . != 215) then . + 32 else . end) | implode; # é too
def person: (if (.real_name // "") == "" then .name else .real_name end) | line;
'

mantis_usage() {
  local c d
  printf '%s\n\n' "$(df_tr 'Mantis tickets. ID defaults to the number in the current branch name (fix/12345-slug).')"
  while IFS=';' read -r c d; do printf '  %-38s%s\n' "$c" "$(df_tr "$d")"; done <<'USAGE'
mantis [ID] [full];show a ticket with its 5 latest notes, or all of them (full)
mantis-changes [ID];list every change of the ticket, oldest first
mantis-list;list my open tickets and show the chosen one
mantis-status [ID] [STATUS];change the status (asks which one without STATUS)
mantis-assign [ID] [USER];assign the ticket (asks to whom without USER)
mantis-note [ID] [--public] [TEXT];add a private note (TEXT, stdin or $EDITOR)
mantis-open [ID];open the ticket in the browser
USAGE
  cat <<'EXAMPLES'

  mantis 12345 full
  mantis-status 12345 resolved
  git log -3 --oneline | mantis-note 12345
EXAMPLES
  printf '\n%s\n' "$(df_tr 'Exit status: 0 done, 1 failed or cancelled, 2 wrong usage.')"
}

# mantis_need VAR: VAR is set.
mantis_need() {
  [ -z "${!1:-}" ] || return 0
  df_err "%s is not set. Run \"dotfiles var update %s\" (\"dotfiles var add\" if the key does not exist), then try again." "$1" "$1"
  return 1
}

mantis_need_url() {
  mantis_need MANTIS_URL || return 1
  MANTIS_URL=${MANTIS_URL%/}
  case "$MANTIS_URL" in http://*|https://*) return 0 ;; esac
  df_err "MANTIS_URL must start with https://. Run \"dotfiles var update MANTIS_URL\"."
  return 1
}

mantis_env() {
  local c
  mantis_need_url && mantis_need MANTIS_TOKEN || return 1
  for c in curl jq; do
    command -v "$c" >/dev/null 2>&1 || { df_err "%s is missing: install it, then try again." "$c"; return 1; }
  done
}

# mantis_api GET|POST|PATCH PATH: JSON answer on stdout; the JSON body of POST and PATCH on stdin.
mantis_api() {
  local method=$1 path=$2 token out code msg
  # -g: the brackets of config?option[]= are not a curl pattern.
  set -- -sS -g --connect-timeout 10 --max-time 60 -w '\n%{http_code}'
  [ "$method" = GET ] || set -- "$@" -X POST -H 'Content-Type: application/json' --data-binary @-
  # A proxy in front of Mantis may refuse PATCH (405).
  [ "$method" != PATCH ] || set -- "$@" -H 'X-HTTP-Method-Override: PATCH'
  # The token goes through a file descriptor, never argv (\ and " escaped for the curl config format).
  token=$(printf '%s' "$MANTIS_TOKEN" | sed 's/[\\"]/\\&/g')
  if ! out=$(curl "$@" -K <(printf 'header = "Authorization: %s"\n' "$token") "$MANTIS_URL/api/rest/$path"); then
    df_err "No usable answer from %s (see the curl message above): check the network and MANTIS_URL." "$MANTIS_URL"
    [ "$method" = GET ] || df_warn "The change may have been made anyway: check the ticket before trying again."
    return 1
  fi
  code=${out##*$'\n'}; out=${out%$'\n'*}
  case "$code" in
    2??)
      if [ "$(printf '%s' "$out" | jq -r type 2>/dev/null)" = object ]; then printf '%s\n' "$out"; return 0; fi
      df_err "Mantis answered with something other than JSON (a login page?): check MANTIS_URL and MANTIS_TOKEN." ;;
    401|403) df_err "Mantis refused the request (HTTP %s): check MANTIS_TOKEN and your rights on this ticket." "$code" ;;
    *)
      msg=$(printf '%s' "$out" | jq -r "$MANTIS_JQ"'.message | line' 2>/dev/null)
      df_err "Mantis answered HTTP %s: %s" "$code" "${msg:-$(df_tr 'no details, check MANTIS_URL')}" ;;
  esac
  return 1
}

# mantis_get JSON [JQ_OPTIONS...] FILTER: FILTER on JSON, with the MANTIS_JQ helpers.
mantis_get() {
  local json=$1 filter=${!#}
  shift
  printf '%s' "$json" | jq -r "${@:1:$(($# - 1))}" "$MANTIS_JQ$filter"
}

# mantis_issue ID: the API answer for a ticket that exists.
mantis_issue() {
  local json
  json=$(mantis_api GET "issues/$1") || return 1
  mantis_get "$json" -e '.issues[0].id' >/dev/null 2>&1 || { df_err "Ticket #%s not found." "$1"; return 1; }
  printf '%s\n' "$json"
}

mantis_url() { printf '%s/view.php?id=%s' "$MANTIS_URL" "$1"; }

mantis_digits() { case "$1" in ''|*[![:digit:]]*) return 1 ;; esac; }

# mantis_id [ID]: ID checked, or the number in the current branch name.
mantis_id() {
  local id=${1:-}
  if [ -z "$id" ]; then
    id=$(git symbolic-ref --short -q HEAD 2>/dev/null | sed -nE 's#^(.*/)?0*([0-9]{5,7})([^0-9].*)?$#\2#p')
    [ -n "$id" ] || { df_err "Which ticket? The current branch name holds no number (expected: fix/12345-slug). Give the ID, e.g. mantis 12345."; return 2; }
  fi
  mantis_digits "$id" || { df_err "Invalid ticket number: \"%s\". Digits only, e.g. 12345." "$id"; return 2; }
  printf '%s\n' "$id"
}

# mantis_args [ID] [VALUE]: sets the caller's id and value; a single argument is the ID if made of digits.
mantis_args() {
  id='' value=''
  case $# in
    0) ;;
    1) if mantis_digits "$1"; then id=$1; else value=$1; fi ;;
    2) id=$1 value=$2 ;;
    *) df_err "Too many arguments. Quote a value that holds spaces."; return 2 ;;
  esac
  id=$(mantis_id "$id")
}

mantis_cancelled() { df_warn "Cancelled, nothing changed."; return 1; }

# mantis_pick HEADER: stdin = "key<TAB>text" rows; prints the key of the chosen row, 1 = cancelled.
mantis_pick() {
  local rows row n='' i=0
  rows=$(cat)
  if command -v fzf >/dev/null 2>&1; then
    # No preview: one set in FZF_DEFAULT_OPTS would run a command on ticket text.
    row=$(printf '%s\n' "$rows" | fzf --no-multi --layout=reverse --delimiter='\t' --with-nth=2.. --preview='' --header="$1") || return 1
  else
    printf '%s\n' "$1" >&2
    while IFS= read -r row; do i=$((i + 1)); printf '%3d) %s\n' "$i" "${row#*$'\t'}" >&2; done <<EOF
$rows
EOF
    printf '%s ' "$(df_tr 'Number (Enter to cancel):')" >&2
    IFS= read -r n </dev/tty && mantis_digits "$n" || return 1
    row=$(printf '%s\n' "$rows" | awk -v n="$n" 'NR == n + 0')
  fi
  [ -n "$row" ] || return 1
  printf '%s\n' "${row%%$'\t'*}"
}

mantis_show() {
  local id='' full='' json a older
  for a in "$@"; do
    case "$a" in
      full|--full) full=1 ;;
      *) [ -z "$id" ] || { df_err "Too many arguments. Usage: mantis [ID] [full]"; return 2; }; id=$a ;;
    esac
  done
  id=$(mantis_id "$id") || return
  json=$(mantis_issue "$id") || return
  older=$(($(mantis_get "$json" '.issues[0].notes // [] | length') - 5))
  [ -z "$full" ] && [ "$older" -gt 0 ] || older=0
  mantis_get "$json" --arg url "$(mantis_url "$id")" --arg status "$(df_tr 'Status')" --arg priority "$(df_tr 'Priority')" \
    --arg project "$(df_tr 'Project')" --arg reporter "$(df_tr 'Reporter')" --arg handler "$(df_tr 'Handler')" \
    --arg nobody "$(df_tr 'nobody')" --arg description "$(df_tr 'Description')" --arg steps "$(df_tr 'Steps to reproduce')" \
    --arg attachments "$(df_tr 'Attachments')" --arg notes "$(df_tr 'Notes')" --arg private "$(df_tr 'private')" \
    --argjson older "$older" --arg hidden "$(df_t '%d older note(s): mantis %s full' "$older" "$id")" '
    def section($title): if . == "" then empty else "", "\($title):", . end;
    .issues[0]
    | "#\(.id) \(.summary | line)",
      "\($status): \(.status | title)",
      "\($priority): \(.priority | title)",
      "\($project): \(.project.name | line)",
      "\($reporter): \(.reporter | person)",
      "\($handler): \(if .handler then .handler | person else $nobody end)",
      $url,
      (.description | clean | section($description)),
      (.steps_to_reproduce | clean | section($steps)),
      ([(.attachments // [])[], ((.notes // [])[].attachments // [])[]] | unique_by(.id) | map(.filename | line) | join("\n") | section($attachments)),
      (.notes // [] | sort_by(.id) | select(. != [])
        | "", "\($notes) (\(length)):",
          (if $older > 0 then $hidden else empty end),
          (.[$older:][]
            | "", "--- \(.reporter | person), \(.created_at | line | .[0:16] | sub("T"; " "))\(if .view_state.name == "private" then " [\($private)]" else "" end)",
              (.text | clean)))'
}

mantis_changes() {
  local id json
  [ $# -le 1 ] || { df_err "Too many arguments. Usage: mantis-changes [ID]"; return 2; }
  id=$(mantis_id "$@") || return
  json=$(mantis_issue "$id") || return
  mantis_get "$json" --arg none "$(df_tr '(none)')" --arg empty "$(df_t 'No recorded change on #%s.' "$id")" '
    def side: if test("^ *$") then $none else . end;
    .issues[0]
    | "#\(.id) \(.summary | line)",
      (if (.history // []) == [] then $empty else .history[]
        | "\(.created_at | line | .[0:16] | sub("T"; " ")) · \(.user | person) · \(.message | line)"
          + (.change | line | if . == "" then "" else ": " + (split(" => ") | if length == 1 then .[0]
              else (.[0] | side) + " → " + (.[1:] | join(" => ") | side) end) end)
      end)'
}

mantis_list() {
  local json rows id
  [ $# -eq 0 ] || { df_err "Too many arguments. Usage: mantis-list"; return 2; }
  # shortcut: first 50 tickets only, follow the pages when someone has more open tickets.
  json=$(mantis_api GET 'issues?filter_id=assigned&page_size=50&page=1&select=id,summary,status,project') || return
  rows=$(mantis_get "$json" '(.issues // [])[] | [(.id, .id | tostring), (.status | title), (.project.name | line), (.summary | line)] | join("\t")') || return
  [ -n "$rows" ] || { df_warn "No open ticket is assigned to you."; return 0; }
  [ "$(printf '%s\n' "$rows" | wc -l)" -lt 50 ] || df_warn "Only the first 50 tickets are listed."
  if ! df_is_tty; then printf '%s\n' "$rows" | cut -f2-; return 0; fi
  id=$(printf '%s\n' "$rows" | mantis_pick "$(df_tr 'My open tickets')") || { mantis_cancelled; return; }
  mantis_show "$id"
}

# mantis_patch ID OLD FIELD SHOWN WANTED: send the body on stdin, check that FIELD is WANTED in the
# answer, print old -> new. FIELD and SHOWN are jq filters on the ticket.
mantis_patch() {
  local json
  json=$(mantis_api PATCH "issues/$1") || return
  if ! mantis_get "$json" -e --arg want "$5" ".issues[0] | $3"' | tostring | lower == ($want | lower)' >/dev/null 2>&1; then
    df_err "Mantis did not confirm the change on #%s: check %s" "$1" "$(mantis_url "$1")"
    return 1
  fi
  df_ok "#%s %s: %s -> %s" "$1" "$(mantis_get "$json" '.issues[0].summary | line')" "$2" "$(mantis_get "$json" ".issues[0] | $4")"
}

mantis_status() {
  local id value json conf old rows allowed sid
  mantis_args "$@" || return
  json=$(mantis_issue "$id") || return
  old=$(mantis_get "$json" '.issues[0].status | title')
  conf=$(mantis_api GET "config?option[]=status_enum_string&option[]=status_enum_workflow&project_id=$(mantis_get "$json" '.issues[0].project.id | tonumber')") || return
  # Rows: id, label, and the name when it differs, in the order of the workflow (its first entry is the
  # default next status). No workflow, or no entry for the current status: every status.
  rows=$(mantis_get "$conf" --arg now "$(mantis_get "$json" '.issues[0].status.id')" '
    (.configs // [] | map({(.option): .value}) | add) as $c
    | ($c.status_enum_string // []) as $all
    | ($c.status_enum_workflow | if type == "object" then .[$now] else null end) as $next
    | (if $next == null then $all[]
       else ($next | scan("(?:^|,)\\s*([0-9]+):") | .[0]) as $i | $all[] | select(.id | tostring == $i) end)
    | select(.id | tostring != $now)
    | [(.id | tostring), title] + (if .name == .label then [] else [.name | line] end) | join("\t")') || return
  [ -n "$rows" ] || { df_err "Mantis offers no other status from \"%s\"." "$old"; return 1; }
  allowed=$(printf '%s\n' "$rows" | awk -F'\t' '{ printf "%s%s", s, $2; s = ", " }')
  if [ -n "$value" ]; then
    # All digits here means a status id: mantis_args takes a lone number as the ticket.
    sid=$(printf '%s\n' "$rows" | jq -Rr --arg want "$value" "$MANTIS_JQ"'split("\t") | select(any(.[]; lower == ($want | lower))) | .[0]' | head -n 1)
    [ -n "$sid" ] || { df_err "Status \"%s\" is not possible from \"%s\". Possible: %s." "$value" "$old" "$allowed"; return 1; }
  elif df_is_tty; then
    sid=$(printf '%s\n' "$rows" | mantis_pick "$(df_t 'New status of #%s (now: %s)' "$id" "$old")") || { mantis_cancelled; return; }
  else
    df_err "No terminal to choose from: give the status. Possible: %s." "$allowed"
    return 2
  fi
  jq -n --arg id "$sid" '{status: {id: ($id | tonumber)}}' | mantis_patch "$id" "$old" .status.id '.status | title' "$sid"
}

mantis_assign() {
  local id value json me old uid=''
  mantis_args "$@" || return
  json=$(mantis_issue "$id") || return
  old=$(mantis_get "$json" --arg nobody "$(df_tr 'nobody')" '.issues[0].handler | if . then person else $nobody end')
  if [ -z "$value" ]; then
    df_is_tty || { df_err "No terminal to choose from: give the user name, e.g. mantis-assign %s jdoe" "$id"; return 2; }
    me=$(mantis_api GET users/me) || return
    uid=$({ mantis_get "$json" --argjson me "$(mantis_get "$me" '{id, name, real_name}')" --arg reporter "$(df_tr 'reporter')" \
        --arg handler "$(df_tr 'handler')" --arg author "$(df_tr 'note author')" --arg monitor "$(df_tr 'monitor')" --arg self "$(df_tr 'me')" '
        .issues[0]
        | [(.reporter | . + {role: $reporter}), (.handler | . + {role: $handler}), ((.notes // [])[].reporter | . + {role: $author}),
           ((.monitors // [])[] | . + {role: $monitor}), ($me + {role: $self})]
        | map(select(.id)) | group_by(.id)[] | "\(.[0].id)\t\(.[0] | person) (\(map(.role) | unique | join(", ")))"'
      printf '\t%s\n' "$(df_tr 'other...')"; } \
      | mantis_pick "$(df_t 'Assign #%s to (now: %s)' "$id" "$old")") || { mantis_cancelled; return; }
    if [ -z "$uid" ]; then # other...
      printf '%s ' "$(df_tr 'User name (Enter to cancel):')" >&2
      IFS= read -r value </dev/tty
      [ -n "$value" ] || { mantis_cancelled; return; }
    fi
  fi
  if [ -n "$uid" ]; then
    jq -n --arg id "$uid" '{handler: {id: ($id | tonumber)}}' | mantis_patch "$id" "$old" .handler.id '.handler | person' "$uid"
  else
    jq -n --arg name "$value" '{handler: {name: $name}}' | mantis_patch "$id" "$old" .handler.name '.handler | person' "$value"
  fi
}

# mantis_keep FILE: the note was not sent, do not lose what was typed in the editor.
mantis_keep() {
  [ -n "$1" ] || return 0
  if [ -s "$1" ]; then df_warn "Your text is kept in %s" "$1"; else rm -f "$1"; fi
}

mantis_note() {
  local id='' text='' view=private file='' json got shown
  while [ $# -gt 0 ]; do
    case "$1" in
      --public) view=public ;;
      --) shift; text="${text:+$text }$*"; break ;;
      --*) df_err "Unknown option: %s. Put -- before a text that starts with --." "$1"; return 2 ;;
      *) if [ -z "$id$text" ] && mantis_digits "$1"; then id=$1; else text="${text:+$text }$1"; fi ;;
    esac
    shift
  done
  id=$(mantis_id "$id") || return
  if [ -n "$text" ]; then :
  elif [ -t 0 ]; then
    file=$(mktemp "${TMPDIR:-/tmp}/mantis-note.XXXXXX") || { df_err "Cannot create a temporary file in %s." "${TMPDIR:-/tmp}"; return 1; }
    # shellcheck disable=SC2086 # EDITOR may hold arguments (code --wait)
    ${EDITOR:-vi} "$file" </dev/tty >/dev/tty || { mantis_keep "$file"; mantis_cancelled; return; }
    text=$(cat "$file")
  else
    text=$(cat)
  fi
  case "$text" in
    *[![:space:]]*) ;;
    *) [ -z "$file" ] || rm -f "$file"; df_err "Empty note: nothing sent."; return 1 ;;
  esac
  if [ "$view" = public ] && ! df_confirm "$(df_t "Post this note on #%s as PUBLIC (the client can read it)?" "$id")" n; then
    df_warn "Nothing sent: a public note needs a yes (in a script: DOTFILES_ASSUME=yes)."
    mantis_keep "$file"
    return 1
  fi
  json=$(printf '%s' "$text" | jq -Rs --arg view "$view" '{text: ., view_state: {name: $view}}' | mantis_api POST "issues/$id/notes") \
    || { mantis_keep "$file"; return 1; }
  [ -z "$file" ] || rm -f "$file"
  got=$(mantis_get "$json" '.note.view_state.name // "?" | line')
  if [ "$got" != "$view" ]; then
    df_err "The note was sent as %s but Mantis says it is \"%s\": check it now on %s" "$view" "$got" "$(mantis_url "$id")"
    return 1
  fi
  if [ "$view" = public ]; then shown=$(df_tr 'public note added'); else shown=$(df_tr 'private note added'); fi
  df_ok "#%s %s: %s" "$id" "$(mantis_get "$json" '.issue.summary | line')" "$shown"
}

mantis_open() {
  local id url c
  [ $# -le 1 ] || { df_err "Too many arguments. Usage: mantis-open [ID]"; return 2; }
  id=$(mantis_id "$@") || return
  url=$(mantis_url "$id")
  case "$(df_os)" in macos) set -- open ;; wsl) set -- wslview xdg-open ;; *) set -- xdg-open ;; esac
  for c in "$@"; do
    if command -v "$c" >/dev/null 2>&1; then "$c" "$url"; return; fi
  done
  df_err "No command to open a browser (%s). Open it yourself: %s" "$*" "$url"
  return 1
}

# Sourced: stop here, the functions are all the caller wants.
[ "${BASH_SOURCE[0]}" = "$0" ] || return 0

cmd=${1:-help}
[ $# -gt 0 ] && shift
case "${1:-}" in -h|--help) cmd=help ;; esac
case "$cmd" in
  help|-h|--help) mantis_usage ;;
  open) mantis_need_url && mantis_open "$@" ;;
  show|changes|list|status|assign|note) mantis_env && "mantis_$cmd" "$@" ;;
  *) df_err "Unknown command: %s. Run \"mantis --help\"." "$cmd"; exit 2 ;;
esac
