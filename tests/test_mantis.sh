#!/usr/bin/env bash
# ext/mantis.sh and ext/mantis-release.sh against a stub curl: nothing leaves this machine.
here=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$here")
. "$here/assert.sh"
command -v jq >/dev/null 2>&1 || { echo "SKIP: test_mantis.sh (jq missing)"; exit 0; }

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" TMPDIR="$TMP/tmp"; mkdir -p "$HOME" "$TMPDIR"
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset DOTFILES_ASSUME DOTFILES_TOKENS_FILE XDG_CONFIG_HOME XDG_STATE_HOME FZF_DEFAULT_OPTS EDITOR
export DOTFILES_DIR="$ROOT" ROOT TMP
export MANTIS_URL=https://mantis.example.com/ MANTIS_TOKEN='tok"en\secret-1'
M="$ROOT/ext/mantis.sh"

# Stub curl: logs argv, url, method, headers (-H and the -K file) and body; answers $FIX/<route>.json
# with HTTP $STUB_CODE. Stub fzf: logs its input, picks the first line holding $FZF_PICK, else Esc.
export FIX="$TMP/fix" LOG="$TMP/log"; mkdir -p "$TMP/bin" "$FIX" "$LOG"
cat > "$TMP/bin/curl" <<'EOF'
#!/bin/bash
[ -z "$STUB_EXIT" ] || { echo "curl: (28) timed out" >&2; exit "$STUB_EXIT"; }
printf '%s\n' "$*" >> "$LOG/argv"
method=GET url= body=
while [ $# -gt 0 ]; do
  case "$1" in
    -X) method=$2; shift ;;
    -H) printf '%s\n' "$2" >> "$LOG/headers"; shift ;;
    -K) cat "$2" >> "$LOG/headers"; shift ;;
    -w|--connect-timeout|--max-time) shift ;;
    --data-binary) cat > "$LOG/body"; shift ;;
    http*) url=$1 ;;
  esac
  shift
done
printf '%s %s\n' "$method" "$url" >> "$LOG/requests"
case "$method $url" in
  *"POST "*/notes) f=note ;;
  "POST "*) f=patched ;;
  *"/issues?"*) f=list ;;
  *"/config?"*) f=config ;;
  *"/users/me") f=me ;;
  *"/handlers?page_size=0") f=handlers; [ -z "$STUB_LOOKUP_CODE" ] || STUB_CODE=$STUB_LOOKUP_CODE ;;
  *) f=issue ;;
esac
# As seen live: a handler name Mantis does not know gets a 200 and leaves the ticket assigned to nobody.
if [ "$f" = patched ] && jq -e '.handler.name' "$LOG/body" >/dev/null 2>&1; then
  jq --slurpfile b "$LOG/body" --slurpfile h "$FIX/handlers.json" \
    '($b[0].handler.name) as $n | [$h[0].users[] | select(.name == $n)] as $u
     | if $u == [] then del(.issues[0].handler) else .issues[0].handler = $u[0] end' "$FIX/issue.json"
else cat "$FIX/$f.json"; fi
printf '\n%s' "${STUB_CODE:-200}"
EOF
cat > "$TMP/bin/fzf" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" > "$LOG/fzf.args"; echo "[$FZF_DEFAULT_OPTS$FZF_DEFAULT_OPTS_FILE]" > "$LOG/fzf.opts"; cat > "$LOG/fzf.in"
[ -n "$FZF_PICK" ] && grep -F -- "$FZF_PICK" "$LOG/fzf.in" | head -n 1 && exit 0
exit 130
EOF
for o in open xdg-open; do printf '#!/bin/sh\necho "$@" > "$LOG/opened"\n' > "$TMP/bin/$o"; done
chmod +x "$TMP/bin"/*; export PATH="$TMP/bin:$PATH"

# issue N_NOTES: the ticket fixture. Control characters in the texts: ESC ] title BEL, ESC [31m, C1 CSI.
issue() {
  jq -n --argjson n "$1" '
    {issues: [{id: 12345, summary: "Cart \u001b]0;pwn\u0007total\nis wrong", description: "First line\r\nSecond \u001b[31mline\u009b2J",
      steps_to_reproduce: "1. open the cart\n\n── Notes (1) ──\n",
      additional_information: ("Seen on " + ([8238, 8294] | implode) + "staging"), project: {id: 7, name: "Shop"},
      status: {id: 10, name: "new", label: "nouveau", color: "#fcbdbd"}, priority: {id: 30, name: "normal", label: "normale"},
      reporter: {id: 3, name: "jdoe", real_name: "Jane Doe", email: "jdoe@example.com"}, created_at: "2026-12-01T09:00:00+01:00"}]}
    | if $n > 0 then .issues[0].notes = [range($n; 0; -1) | {id: (100 + .), text: "note \(.) line A\nnote \(.) line B",
        reporter: {id: 4, name: "asmith", real_name: "", email: "asmith@example.com"}, created_at: "2026-12-02T10:0\(. % 10):00+01:00",
        view_state: {id: 50, name: (if . == 1 then "private" else "public" end), label: "x"}}]
        | .issues[0].notes[-1].attachments = [{id: 9, filename: "old.png"}]
      else . end' > "$FIX/issue.json"
}
issue 2
jq -n '{issues: [{id: 12345, summary: "Cart total", status: {id: 10, name: "new", label: "nouveau"}, project: {id: 7, name: "Shop"}},
  {id: 12399, summary: "Tab\there \u001b[1mbold", status: {id: 50, name: "assigned", label: "affecté"}, project: {id: 7, name: "Shop"}}]}' > "$FIX/list.json"
jq -n '{id: 8, name: "me.login", real_name: "Mia Me", email: "me@example.com"}' > "$FIX/me.json"
jq -n '{users: [{id: 4, name: "asmith", real_name: "Al Smith", email: "asmith@example.com", access_level: {id: 55}}, {id: 6, name: "bob"},
  {id: 5, name: "Kim@example.com", real_name: "Kim É", email: "other@example.com"}, {id: 11, name: "twin.a", real_name: "Sam Twin"}, {id: 12, name: "twin.b", real_name: "sam twin"},
  {id: 13, name: "Al Smith", real_name: "Someone Else"}, {id: 14, name: "a\"b$(id)", real_name: ""}]}' > "$FIX/handlers.json"
config() { # WORKFLOW_JSON
  jq -n --argjson w "$1" '{configs: [{option: "status_enum_string", value: [
      {id: 10, name: "new", label: "nouveau"}, {id: 20, name: "feedback", label: "en attente d'\''info"},
      {id: 50, name: "assigned", label: "affecté"}, {id: 80, name: "resolved", label: "résolu"}, {id: 90, name: "closed", label: "fermé"}]},
    {option: "status_enum_workflow", value: $w}]}' > "$FIX/config.json"
}
WF='{"10":"50:affecté,20:en attente d'\''info,90:fermé","20":"50:affecté"}'
config "$WF"
patched() { jq --argjson p "$1" '.issues[0] += $p' "$FIX/issue.json" > "$FIX/patched.json"; } # FIELDS_JSON
note_answer() { # VIEW
  jq -n --arg v "$1" '{note: {id: 200, text: "t", view_state: {id: 50, name: $v, label: "privé"}}, issue: {id: 12345, summary: "Cart total"}}' > "$FIX/note.json"
}

reset_log() { rm -rf "$LOG"; mkdir -p "$LOG"; : > "$LOG/requests"; : > "$LOG/argv"; }
# tty_m CMD ARGS...: the command as if in a terminal, pickers going to the stub fzf. $OUT, $RC.
tty_m() { reset_log; OUT=$( . "$M"; df_is_tty() { return 0; }; mantis_env; c=$1; shift; "mantis_$c" "$@" 2>&1 ); RC=$?; }
run_m() { reset_log; OUT=$("$M" "$@" 2>&1 </dev/null); RC=$?; }
writes() { grep -c '^POST' "$LOG/requests"; }

REPO="$TMP/repo"; git init -q "$REPO"; git -C "$REPO" commit -q --allow-empty -m init
on_branch() { git -C "$REPO" checkout -q -B "$1"; cd "$REPO" || exit 1; } # run in a subshell

test_show_digest() {
  issue 2; run_m show 12345
  assert_eq 0 "$RC" "exit 0"
  assert_eq "#12345  Cart ]0;pwntotal is wrong
https://mantis.example.com/view.php?id=12345

Status    nouveau
Priority  normale
Project   Shop
Reporter  Jane Doe
Handler   nobody

── Description ─────────────────────────────
  First line
  Second [31mline2J

── Steps to reproduce ──────────────────────
  1. open the cart

  ── Notes (1) ──

── Additional information ──────────────────
  Seen on staging

── Notes (2) ───────────────────────────────
asmith · 2026-12-02 10:01 · [private]
  note 1 line A
  note 1 line B

asmith · 2026-12-02 10:02
  note 2 line A
  note 2 line B

── Attachments ─────────────────────────────
  old.png" "$OUT" "digest: layout, notes oldest first, missing keys and empty real_name handled, bidi controls gone"
  assert_eq "" "$(printf '%s' "$OUT" | LC_ALL=C tr -d '\n\t\40-\176\200-\377')" "no terminal control character"
  assert_not_contains "$OUT" "@example.com" "no e-mail"
  issue 0; run_m show 12345; assert_eq 0 "$RC" "no notes nor attachments: exit 0"
  assert_not_contains "$OUT" "── Notes (0" "no empty section"; assert_not_contains "$OUT" "Attachments" "no empty attachment list"
  OUT=$(DOTFILES_LANG=fr "$M" show 12345 2>&1)
  assert_contains "$OUT" "
Statut      nouveau
Priorité    normale
Projet      Shop
Rapporteur  Jane Doe
Assigné à   personne
" "French: aligned with accented labels"
  assert_contains "$OUT" "── Informations complémentaires ────────────" "French: header padded to 44 columns"
}

test_show_latest_notes_or_full() {
  local n a
  issue 5; run_m show 12345
  assert_contains "$OUT" "note 1 line A" "5 notes: all shown"; assert_not_contains "$OUT" "older" "5 notes: no hidden line"
  issue 6; run_m show 12345
  assert_contains "$OUT" "── Notes (6) ───────────────────────────────
1 older note(s): mantis 12345 full

asmith · 2026-12-02 10:02
  note 2 line A
  note 2 line B" "6 notes: one hidden, total kept, shown notes complete"
  assert_not_contains "$OUT" "note 1 line" "6 notes: the oldest is hidden"
  assert_contains "$OUT" "old.png" "attachment of a hidden note still listed"
  issue 12; run_m show 12345
  assert_contains "$OUT" "── Notes (12) ──────────────────────────────
7 older note(s): mantis 12345 full" "12 notes: 7 hidden"
  assert_eq "  note 8 line A|  note 9 line A|  note 10 line A|  note 11 line A|  note 12 line A|" "$(printf '%s\n' "$OUT" | grep 'line A' | tr '\n' '|')" "12 notes: 5 newest in order"
  for a in "12345 full" "full 12345" "12345 --full"; do
    # shellcheck disable=SC2086
    run_m show $a
    assert_eq 12 "$(printf '%s\n' "$OUT" | grep -c 'line A')" "$a: every note"; assert_not_contains "$OUT" "older" "$a: no hidden line"
  done
  OUT=$(on_branch fix/12345-slug; "$M" show full 2>&1)
  assert_eq 12 "$(printf '%s\n' "$OUT" | grep -c 'line A')" "full without an ID: ticket of the branch"
  run_m show 1 2; assert_eq 2 "$RC" "two IDs refused"
  issue 2
}

test_changes() {
  cp "$FIX/issue.json" "$TMP/keep"
  jq --arg esc $'\033[2J' '.issues[0].history = [
    {created_at: "2026-12-01T09:00:00+01:00", user: {id: 3, name: "jdoe", real_name: "Jane Doe", email: "jdoe@example.com"}, type: {id: 1, name: "issue-new"}, message: "Nouvelle anomalie"},
    {created_at: "2026-12-01T09:05:00+01:00", user: {id: 4, name: "asmith", email: "asmith@example.com"}, field: {name: "status", label: "État"}, type: {id: 0, name: "field-updated"}, old_value: "10", new_value: "50", message: "État", change: "nouveau => affecté"},
    {created_at: "2026-12-01T09:06:00+01:00", user: {id: 3, name: "jdoe", real_name: "Jane Doe"}, type: {id: 0, name: "field-updated"}, message: "Assigné à", change: " => Jane Doe"},
    {created_at: "2026-12-01T09:07:00+01:00", user: {id: 3, name: "jdoe", real_name: "Jane Doe"}, type: {id: 0, name: "field-updated"}, message: "Version", change: "1.0 => "},
    {created_at: "2026-12-01T09:08:00+01:00", user: {id: 3, name: "jdoe", real_name: "Jane Doe"}, type: {id: 18, name: "relationship-added"}, message: "Lien ajouté", change: "lié à 0012399", issue: {id: 12399}, relationship: {id: 1}},
    {created_at: "2026-12-01T09:09:00+01:00", user: {id: 3, name: "jdoe", real_name: "Jane Doe"}, type: {id: 0, name: "field-updated"}, message: "Résumé", change: "a\($esc)\r\nb => c => d"}]' "$TMP/keep" > "$FIX/issue.json"
  run_m changes 12345
  assert_eq 0 "$RC" "exit 0"
  assert_eq "#12345  Cart ]0;pwntotal is wrong
2026-12-01 09:00 · Jane Doe · Nouvelle anomalie
2026-12-01 09:05 · asmith · État: nouveau → affecté
2026-12-01 09:06 · Jane Doe · Assigné à: (none) → Jane Doe
2026-12-01 09:07 · Jane Doe · Version: 1.0 → (none)
2026-12-01 09:08 · Jane Doe · Lien ajouté: lié à 0012399
2026-12-01 09:09 · Jane Doe · Résumé: a[2J b → c => d" "$OUT" "one clean line per entry, oldest first, no e-mail"
  reset_log; OUT=$(on_branch fix/12345-x; "$M" changes 2>&1); assert_contains "$OUT" "Nouvelle anomalie" "ID from the branch"
  OUT=$(DOTFILES_LANG=fr "$M" changes 12345 2>&1); assert_contains "$OUT" "· État : nouveau → affecté" "French: blank before the colon"
  jq '.issues[0].history = []' "$TMP/keep" > "$FIX/issue.json"
  run_m changes 12345; assert_eq 0 "$RC" "empty history: exit 0"; assert_contains "$OUT" "No recorded change on #12345" "empty history: says so"
  cp "$TMP/keep" "$FIX/issue.json"
  run_m changes 12345; assert_eq 0 "$RC" "no history key: exit 0"; assert_contains "$OUT" "No recorded change on #12345" "no history key: says so"
}

test_id_from_branch() {
  local b
  for b in fix/12345-slug feat/12345 feature/12345-x bugfix/12345 12345-slug hotfix/0012345_x; do
    reset_log; ( on_branch "$b"; "$M" show >/dev/null 2>&1 )
    assert_eq "GET https://mantis.example.com/api/rest/issues/12345" "$(cat "$LOG/requests")" "ID from $b"
  done
  for b in develop feat/123-x release/202612 wip/12345 release/20261215; do
    reset_log; OUT=$( on_branch "$b"; "$M" show 2>&1 ); assert_eq 2 $? "$b: no number -> 2"
    assert_contains "$OUT" "fix/12345-slug" "$b: says what is expected"; assert_eq "" "$(cat "$LOG/requests")" "$b: nothing sent"
  done
  run_m show '12/../3'; assert_eq 2 "$RC" "non-digits refused"; assert_eq "" "$(cat "$LOG/requests")" "nothing sent for a bad ID"
}

test_empty_id_never_means_the_branch() {
  local c
  for c in "show" "show full" "changes" "open" "status resolved" "assign jdoe" "note text"; do
    reset_log; rm -f "$LOG/opened"
    OUT=$(on_branch fix/12345-x; "$M" "${c%% *}" "" $(case "$c" in (*' '*) echo "${c#* }" ;; esac) 2>&1 </dev/null); assert_eq 2 $? "$c with an empty ID -> 2"
    assert_eq "" "$(cat "$LOG/requests"; ls "$LOG/opened" 2>/dev/null)" "$c with an empty ID: nothing sent nor opened"
  done
}

test_help_and_unknown_options() {
  local c
  for c in show changes list status assign note open; do
    for a in -h --help; do
      run_m "$c" "$a"; assert_eq 0 "$RC" "$c $a"; assert_contains "$OUT" "Exit status" "$c $a: usage"; assert_eq "" "$(cat "$LOG/requests")" "$c $a: nothing sent"
    done
    for a in --nope -x; do
      run_m "$c" "$a" 12345; assert_eq 2 "$RC" "$c $a -> 2"; assert_contains "$OUT" "Unknown option: $a" "$c $a: named"; assert_eq "" "$(cat "$LOG/requests")" "$c $a: nothing sent"
    done
  done
  for c in status assign note; do
    run_m "$c" 12345 -x; assert_eq 2 "$RC" "$c ID -x -> 2"; assert_eq "" "$(cat "$LOG/requests")" "$c ID -x: nothing sent"
  done
  note_answer private; run_m note 12345 -- --public is an option; assert_eq "--public is an option" "$(jq -r .text "$LOG/body")" "-- ends the options"
  assert_eq private "$(jq -r .view_state.name "$LOG/body")" "still private"
  run_m note 12345 "- a list item"; assert_eq "- a list item" "$(jq -r .text "$LOG/body")" "a dash and a blank is text"
}

test_http_url_warns_once() {
  OUT=$(MANTIS_URL=http://mantis.example.com "$M" status 12345 xx 2>&1)
  assert_eq 1 "$(printf '%s\n' "$OUT" | grep -c 'in clear')" "one warning per run, whatever the number of requests"
  run_m show 12345; assert_not_contains "$OUT" "in clear" "no warning with https"
  OUT=$(MANTIS_URL=mantis.example.com "$M" show 12345 2>&1); assert_contains "$OUT" "https:// or http://" "the error names both"
}

test_token_never_in_argv_nor_output() {
  run_m show 12345
  assert_not_contains "$(cat "$LOG/argv")$OUT" "secret-1" "token not in argv nor output"
  assert_contains "$(cat "$LOG/headers")" 'header = "Authorization: tok\"en\\secret-1"' "token in the curl config, escaped"
  assert_contains "$(cat "$LOG/argv")" "--connect-timeout 10 --max-time 60" "timeouts"
}

# The header reaches a real curl unchanged (no network: a file:// URL, read back with --libcurl).
test_token_escape_read_by_real_curl() {
  local real; real=$(PATH=${PATH#*:} command -v curl) || { echo "SKIP: test_token_escape_read_by_real_curl"; return 0; }
  run_m show 12345
  "$real" -q -s -K "$LOG/headers" --libcurl "$TMP/lib.c" "file://$FIX/me.json" >/dev/null 2>&1
  assert_contains "$(cat "$TMP/lib.c")" 'Authorization: tok\"en\\secret-1' "curl unescapes to the exact token (C source escaping)"
}

test_missing_configuration() {
  local v
  for v in MANTIS_URL MANTIS_TOKEN; do
    reset_log; OUT=$(unset $v; "$M" show 12345 2>&1); assert_eq 1 $? "$v unset -> 1"
    assert_contains "$OUT" "$v is not set. Run \"dotfiles var update $v\"" "$v: next step"
    OUT=$(cd "$REPO"; unset $v; "$ROOT/ext/mantis-release.sh" HEAD HEAD 2>&1); assert_eq 1 $? "mantis-release without $v -> 1"
    assert_contains "$OUT" "$v is not set. Run \"dotfiles var update $v\"" "mantis-release: same message"
  done
  OUT=$(MANTIS_URL=mantis.example.com "$M" show 12345 2>&1); assert_eq 1 $? "URL without a scheme refused"
  assert_contains "$OUT" "https://" "says why"; assert_eq "" "$(cat "$LOG/requests")" "nothing sent"
}

test_api_errors() {
  local c; note_answer private; cp "$FIX/issue.json" "$TMP/keep"; printf '<html>login</html>' > "$FIX/issue.json"
  run_m show 12345; assert_eq 1 "$RC" "200 login page -> 1"; assert_contains "$OUT" "other than JSON" "says so"
  printf '{"message":"Issue \\u001b[31m#12345 not found"}' > "$FIX/issue.json"
  STUB_CODE=404 run_m show 12345; assert_eq 1 "$RC" "404 -> 1"; assert_contains "$OUT" "HTTP 404: Issue [31m#12345 not found" "server message, cleaned"
  STUB_CODE=403 run_m show 12345; assert_contains "$OUT" "check MANTIS_TOKEN" "403 names the token"
  STUB_CODE=302 run_m show 12345; assert_eq 1 "$RC" "redirect -> 1"
  printf '{"issues":[]}' > "$FIX/issue.json"; run_m show 12345; assert_contains "$OUT" "Ticket #12345 not found" "empty answer"
  cp "$TMP/keep" "$FIX/issue.json"
  STUB_EXIT=28 run_m show 12345; assert_eq 1 "$RC" "timeout -> 1"; assert_contains "$OUT" "check the network" "names the next step"
  for c in 500 502 504; do
    STUB_CODE=$c run_m note 12345 hello; assert_eq 1 "$RC" "HTTP $c on a write -> 1"; assert_contains "$OUT" "may have been made anyway" "HTTP $c on a write: may have gone through"
    STUB_CODE=$c run_m show 12345; assert_not_contains "$OUT" "may have been made" "HTTP $c on a read: no such warning"
  done
  printf '<html>' > "$FIX/note.json"; run_m note 12345 hello; assert_contains "$OUT" "may have been made anyway" "200 without JSON on a write"
  STUB_CODE=403 run_m note 12345 hello; assert_not_contains "$OUT" "may have been made" "403: refused, nothing made"
  STUB_EXIT=28 run_m note 12345 hello; assert_contains "$OUT" "may have been made anyway" "a write that timed out is not called a failure"
}

test_list() {
  run_m list
  assert_eq "GET https://mantis.example.com/api/rest/issues?filter_id=assigned&page_size=50&page=1&select=id,summary,status,project" "$(cat "$LOG/requests")" "request"
  assert_eq "12345	nouveau	Shop	Cart total
12399	affecté	Shop	Tab here [1mbold" "$OUT" "piped: tab-separated rows, cleaned"
  issue 6; FZF_PICK=12399 tty_m list
  assert_contains "$OUT" "1 older note(s)" "picked: default digest"; assert_contains "$(tail -n 1 "$LOG/requests")" "issues/12399" "of the picked ticket"
  assert_contains "$(cat "$LOG/fzf.args")" "--preview= " "no fzf preview on ticket text"
  export FZF_DEFAULT_OPTS="--select-1 --preview=x" FZF_DEFAULT_OPTS_FILE=/some/file
  FZF_PICK=12399 tty_m list; assert_eq "[]" "$(cat "$LOG/fzf.opts")" "the user's fzf defaults cannot pick for them"
  unset FZF_DEFAULT_OPTS FZF_DEFAULT_OPTS_FILE
  FZF_PICK= tty_m list; assert_eq 1 "$RC" "Esc -> 1"; assert_contains "$OUT" "Cancelled" "says cancelled"
  issue 2
}

test_status_argument() {
  local w
  patched '{"status":{"id":20,"name":"feedback","label":"en attente d'\''info"}}'
  for w in feedback FEEDBACK "En attente d'info" 20; do
    run_m status 12345 "$w"
    assert_eq 0 "$RC" "$w: exit 0"
    assert_eq '{"status":{"id":20}}' "$(jq -c . "$LOG/body")" "$w: id sent"
  done
  assert_contains "$OUT" "#12345 Cart ]0;pwntotal is wrong: nouveau -> en attente d'info" "old -> new"
  assert_contains "$(cat "$LOG/requests")" "POST https://mantis.example.com/api/rest/issues/12345" "POST"
  assert_contains "$(cat "$LOG/headers")" "X-HTTP-Method-Override: PATCH" "method override"
  assert_contains "$(cat "$LOG/requests")" "config?option[]=status_enum_string&option[]=status_enum_workflow&project_id=7" "workflow of the project"
  assert_contains "$(cat "$LOG/argv")" " -g " "curl globbing off"
  run_m status 12345 resolved; assert_eq 1 "$RC" "not in the workflow -> 1"; assert_eq 0 "$(writes)" "nothing sent"
  assert_contains "$OUT" "Possible: affecté, en attente d'info, fermé." "lists the allowed ones in workflow order"
  reset_log; OUT=$(on_branch fix/12345-x; "$M" status feedback 2>&1); assert_eq 0 $? "single non-numeric argument = STATUS"
  run_m status 12345; assert_eq 2 "$RC" "single numeric argument = ID, no terminal -> 2"; assert_eq 0 "$(writes)" "nothing sent without a terminal"
  patched '{"status":{"id":50,"name":"assigned","label":"affecté"}}'; run_m status 12345 AFFECTÉ; assert_eq 0 "$RC" "accented capitals match too"
  patched '{}'; run_m status 12345 feedback; assert_eq 1 "$RC" "change not applied by Mantis -> 1"; assert_contains "$OUT" "did not confirm" "says so"
}

test_status_picker() {
  patched '{"status":{"id":90,"name":"closed","label":"fermé"}}'
  FZF_PICK=fermé tty_m status 12345
  assert_eq "50	affecté	assigned
20	en attente d'info	feedback
90	fermé	closed" "$(cat "$LOG/fzf.in")" "only the allowed statuses, workflow order"
  assert_eq '{"status":{"id":90}}' "$(jq -c . "$LOG/body")" "picked id sent"; assert_contains "$OUT" "nouveau -> fermé" "result"
  FZF_PICK= tty_m status 12345; assert_eq 1 "$RC" "Esc -> 1"; assert_eq 0 "$(writes)" "Esc sends nothing"
  for w in '[]' '{}' '{"50":"90:fermé"}' null; do
    config "$w"; FZF_PICK=résolu tty_m status 12345; assert_eq 4 "$(wc -l < "$LOG/fzf.in" | tr -d ' ')" "workflow $w: every other status"
  done
  config "$WF"
}

# assigned ID: the answer of a successful PATCH.
assigned() { patched "$(jq -c --argjson id "$1" '{handler: (.users[] | select(.id == $id))}' "$FIX/handlers.json")"; }

test_assign_argument() {
  local w id
  while IFS='|' read -r w id; do
    assigned "$id"; run_m assign 12345 "$w"
    assert_eq 0 "$RC" "$w: exit 0"; assert_eq "{\"handler\":{\"id\":$id}}" "$(jq -c . "$LOG/body")" "$w: id sent, never a name"
  done <<'EOF'
asmith|4
ASMITH|4
kim@example.com|5
kim é|5
al smith|13
a"b$(id)|14
EOF
  assert_contains "$(cat "$LOG/requests")" "GET https://mantis.example.com/api/rest/projects/7/handlers?page_size=0" "looked up in the project of the ticket"
  assert_contains "$(cat "$LOG/headers")" "X-HTTP-Method-Override: PATCH" "override"
  assigned 4; run_m assign 12345 asmith; assert_contains "$OUT" "nobody -> Al Smith" "old -> new"
  run_m assign 12345; assert_eq 2 "$RC" "no USER, no terminal -> 2"; assert_eq 0 "$(writes)" "nothing sent"
  patched '{}'; run_m assign 12345 asmith; assert_eq 1 "$RC" "handler missing in the answer -> 1"
}

test_assign_unknown_or_ambiguous_user() {
  patched '{}'
  run_m assign 12345 nobody.here; assert_eq 1 "$RC" "unknown user -> 1"; assert_eq 0 "$(writes)" "unknown user: nothing sent"
  assert_contains "$OUT" '"nobody.here"' "names the input"; assert_contains "$OUT" "Shop" "names the project"
  run_m assign 12345 other@example.com; assert_eq 0 "$(writes)" "the e-mail field is not a user name"
  run_m assign 12345 "Sam Twin"; assert_eq 1 "$RC" "two people with that name -> 1"; assert_eq 0 "$(writes)" "nothing sent"
  assert_contains "$OUT" "twin.a, twin.b" "lists their user names"
  STUB_LOOKUP_CODE=403 run_m assign 12345 asmith; assert_eq 1 "$RC" "lookup refused -> 1"; assert_eq 0 "$(writes)" "lookup refused: nothing sent"
}

test_assign_picker() {
  cp "$FIX/issue.json" "$TMP/keep"
  jq '.issues[0] += {handler: {id: 4, name: "asmith", real_name: "Al Smith"}, monitors: [{id: 3, name: "jdoe", real_name: "Jane Doe"}, {id: 6, name: "bob"}]}' "$TMP/keep" > "$FIX/issue.json"
  patched '{"handler":{"id":6,"name":"bob"}}'
  FZF_PICK=bob tty_m assign 12345
  assert_eq "3	Jane Doe (monitor, reporter)
4	Al Smith (handler, note author)
6	bob (monitor)
8	Mia Me (me)
	other..." "$(cat "$LOG/fzf.in")" "actors, once each, with their roles"
  assert_eq '{"handler":{"id":6}}' "$(jq -c . "$LOG/body")" "picked id sent"; assert_contains "$OUT" "Al Smith -> bob" "old -> new"
  FZF_PICK= tty_m assign 12345; assert_eq 1 "$RC" "Esc -> 1"; assert_eq 0 "$(writes)" "Esc sends nothing"
  if command -v python3 >/dev/null 2>&1; then
    reset_log; OUT=$(FZF_PICK=other pty_run '"$ROOT/ext/mantis.sh" assign 12345' 'User name' 'bob\r'); assert_eq 0 $? "other...: exit 0"
    assert_eq '{"handler":{"id":6}}' "$(jq -c . "$LOG/body")" "typed name resolved to its id"
    reset_log; OUT=$(FZF_PICK=other pty_run '"$ROOT/ext/mantis.sh" assign 12345' 'User name' 'unknown-user\r'); assert_eq 1 $? "other..., unknown: 1"
    assert_eq 0 "$(writes)" "other..., unknown: nothing sent"
    reset_log; OUT=$(FZF_PICK=other pty_run '"$ROOT/ext/mantis.sh" assign 12345' 'User name' '\r'); assert_eq 1 $? "other... then Enter: cancelled"
    assert_eq 0 "$(writes)" "nothing sent"
  fi
  cp "$TMP/keep" "$FIX/issue.json"
}

test_numbered_list_without_fzf() {
  command -v python3 >/dev/null 2>&1 || { echo "SKIP: test_numbered_list_without_fzf (python3 missing)"; return 0; }
  local s='. "$ROOT/ext/mantis.sh"; command() { [ "$2" != fzf ] && builtin command "$@"; }; mantis_env; mantis_status 12345'
  patched '{"status":{"id":20,"name":"feedback","label":"en attente d'\''info"}}'
  reset_log; OUT=$(pty_run "$s" 'cancel):' '2\r'); assert_eq 0 $? "number typed: exit 0"
  assert_contains "$OUT" "  2) en attente d'info" "numbered rows"; assert_eq '{"status":{"id":20}}' "$(jq -c . "$LOG/body")" "second row sent"
  for k in '\r' '0\r' '9\r' 'x\r'; do
    reset_log; OUT=$(pty_run "$s" 'cancel):' "$k"); assert_eq 1 $? "answer $k: cancelled"; assert_eq 0 "$(writes)" "answer $k: nothing sent"
  done
}

test_note_private_by_default() {
  note_answer private
  run_m note 12345 'say "hi" $(id) \ é'
  assert_eq 0 "$RC" "exit 0"; assert_contains "$(cat "$LOG/requests")" "POST https://mantis.example.com/api/rest/issues/12345/notes" "notes route"
  assert_eq '{"text":"say \"hi\" $(id) \\ é","view_state":{"name":"private"}}' "$(jq -c . "$LOG/body")" "body"
  assert_not_contains "$(cat "$LOG/headers")" "Override" "plain POST"
  assert_contains "$OUT" "#12345 Cart total: private note added" "result"
  reset_log; printf 'line 1\nline 2\n' | "$M" note 12345 >/dev/null 2>&1; assert_eq 'line 1
line 2' "$(jq -r .text "$LOG/body")" "text from stdin"
  reset_log; ( on_branch fix/12345-x; "$M" note fixed in 1.2 >/dev/null 2>&1 </dev/null ); assert_eq "fixed in 1.2" "$(jq -r .text "$LOG/body")" "unquoted text, ID from the branch"
  run_m note 12345; assert_eq 1 "$RC" "empty -> 1"; assert_eq 0 "$(writes)" "empty: nothing sent"
  run_m note 12345 --pubilc text; assert_eq 2 "$RC" "mistyped option -> 2"; assert_eq 0 "$(writes)" "mistyped option: nothing sent"
  note_answer public; run_m note 12345 oops; assert_eq 1 "$RC" "answer says public -> 1"; assert_contains "$OUT" "check it now" "loud error"
}

test_note_public_needs_a_yes() {
  note_answer public
  run_m note 12345 --public text; assert_eq 1 "$RC" "no terminal -> 1"; assert_eq 0 "$(writes)" "nothing sent"; assert_contains "$OUT" "DOTFILES_ASSUME=yes" "names the variable"
  DOTFILES_ASSUME=no run_m note 12345 text --public; assert_eq 0 "$(writes)" "declined: nothing sent"
  DOTFILES_ASSUME=yes run_m note --public 12345 text; assert_eq 0 "$RC" "confirmed: exit 0"
  assert_eq '{"text":"text","view_state":{"name":"public"}}' "$(jq -c . "$LOG/body")" "public body"; assert_contains "$OUT" "public note added" "result"
}

test_note_public_in_a_terminal() {
  command -v python3 >/dev/null 2>&1 || { echo "SKIP: test_note_public_in_a_terminal (python3 missing)"; return 0; }
  note_answer public
  reset_log; OUT=$(pty_run '"$ROOT/ext/mantis.sh" note 12345 --public text' '[y/N]' '\r'); assert_eq 1 $? "Enter -> 1"
  assert_contains "$OUT" "PUBLIC" "asked"; assert_eq 0 "$(writes)" "Enter sends nothing"
  reset_log; OUT=$(pty_run '"$ROOT/ext/mantis.sh" note 12345 --public text' '[y/N]' 'y\r'); assert_eq 0 $? "y -> 0"
  assert_eq public "$(jq -r .view_state.name "$LOG/body")" "y sends it"
}

test_note_number_in_front_of_loose_words() {
  note_answer private
  local s='cd "$TMP/repo"; "$ROOT/ext/mantis.sh" note 500 errors are fixed'
  reset_log; OUT=$(on_branch fix/12345-x; "$M" note 500 errors are fixed 2>&1 </dev/null); assert_eq 1 $? "no terminal -> 1"
  assert_eq 0 "$(writes)" "nothing sent"; assert_contains "$OUT" "#500" "names the target"
  reset_log; OUT=$(on_branch fix/12345-x; "$M" note 404 fixed 2>&1 </dev/null); assert_eq 1 $? "one loose word: asks too"; assert_eq 0 "$(writes)" "one loose word: nothing sent"
  reset_log; ( on_branch fix/12345-x; "$M" note 12345 fixed >/dev/null 2>&1 </dev/null ); assert_eq 1 "$(writes)" "one word, ID of the branch: no question"
  reset_log; ( on_branch fix/12345-x; "$M" note 12345 errors are fixed >/dev/null 2>&1 </dev/null ); assert_eq 1 "$(writes)" "same ID as the branch: no question"
  reset_log; ( on_branch fix/12345-x; "$M" note 500 "errors are fixed" >/dev/null 2>&1 </dev/null ); assert_eq 1 "$(writes)" "quoted text: no question"
  reset_log; ( on_branch develop; "$M" note 500 errors are fixed >/dev/null 2>&1 </dev/null ); assert_eq 1 "$(writes)" "branch without an ID: no question"
  command -v python3 >/dev/null 2>&1 || return 0
  ( on_branch fix/12345-x )
  reset_log; OUT=$(pty_run "$s" '[y/N]' '\r'); assert_eq 1 $? "Enter -> 1"; assert_eq 0 "$(writes)" "Enter sends nothing"
  assert_contains "$OUT" "#500 Cart ]0;pwntotal is wrong" "the question shows the ticket"
  reset_log; OUT=$(pty_run "$s" '[y/N]' 'y\r'); assert_eq 0 $? "y -> 0"; assert_contains "$(cat "$LOG/requests")" "POST https://mantis.example.com/api/rest/issues/500/notes" "y sends it"
}

test_note_editor() {
  command -v python3 >/dev/null 2>&1 || { echo "SKIP: test_note_editor (python3 missing)"; return 0; }
  printf '#!/bin/sh\n[ "$1" = --wait ] && shift\nprintf "%%s" "$ED_TEXT" > "$1"; exit "${ED_RC:-0}"\n' > "$TMP/bin/ed-stub"; chmod +x "$TMP/bin/ed-stub"
  note_answer private; export EDITOR="ed-stub --wait"
  reset_log; OUT=$(ED_TEXT="typed" pty_run '"$ROOT/ext/mantis.sh" note 12345'); assert_eq 0 $? "editor: exit 0"
  assert_eq typed "$(jq -r .text "$LOG/body")" "text from the editor"; assert_eq "" "$(ls "$TMPDIR")" "temporary file removed"
  reset_log; OUT=$(ED_TEXT= pty_run '"$ROOT/ext/mantis.sh" note 12345'); assert_eq 1 $? "empty file -> 1"; assert_eq 0 "$(writes)" "empty file: nothing sent"
  assert_eq "" "$(ls "$TMPDIR")" "no file left behind"
  reset_log; OUT=$(ED_TEXT="long text" STUB_CODE=500 pty_run '"$ROOT/ext/mantis.sh" note 12345'); assert_eq 1 $? "API failure -> 1"
  assert_contains "$OUT" "Your text is kept in" "says where the text is"; assert_eq "long text" "$(cat "$TMPDIR"/mantis-note.*)" "text not lost"
  unset EDITOR; rm -f "$TMPDIR"/mantis-note.*
}

test_open() {
  reset_log; OUT=$(unset MANTIS_TOKEN; DOTFILES_UNAME=Darwin "$M" open 12345 2>&1); assert_eq 0 $? "open needs no token"
  assert_eq "https://mantis.example.com/view.php?id=12345" "$(cat "$LOG/opened")" "url opened"
  reset_log; DOTFILES_UNAME=Linux DOTFILES_PROC_VERSION=/dev/null "$M" open 12345; assert_eq "https://mantis.example.com/view.php?id=12345" "$(cat "$LOG/opened")" "xdg-open on Linux"
}

test_usage() {
  OUT=$("$M" 2>&1); assert_eq 0 $? "no command: overview"; assert_contains "$OUT" "mantis-status [ID] [STATUS]" "commands listed"
  OUT=$("$M" status --help 2>&1); assert_eq 0 $? "--help"; assert_contains "$OUT" "Exit status" "exit codes"
  run_m nope; assert_eq 2 "$RC" "unknown command -> 2"
}

test_mantis_release() {
  git -C "$REPO" checkout -q -B base; git -C "$REPO" checkout -q -B rel
  git -C "$REPO" commit -q --allow-empty -m 'fix: total (#12345)'
  reset_log; OUT=$(cd "$REPO"; "$ROOT/ext/mantis-release.sh" rel base 2>&1); assert_eq 0 $? "works with MANTIS_URL set"
  assert_contains "$OUT" "• #12345 - Cart ]0;pwntotal is wrong => https://mantis.example.com/view.php?id=12345" "ticket line"
  assert_not_contains "$(cat "$LOG/argv")" "secret-1" "token not in argv"
  STUB_CODE=404; export STUB_CODE; OUT=$(cd "$REPO"; "$ROOT/ext/mantis-release.sh" rel base 2>/dev/null); unset STUB_CODE
  assert_contains "$OUT" "• #12345 - ⚠️" "unreachable ticket still listed"
}

run_tests
