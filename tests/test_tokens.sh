#!/usr/bin/env bash
here=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$here")
. "$here/assert.sh"

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"; mkdir -p "$HOME"
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset DOTFILES_ASSUME
export DOTFILES_DIR="$ROOT" DOTFILES_TOKENS_FILE="$TMP/tokens" XDG_CONFIG_HOME="$TMP/cfg"
DF="$ROOT/bin/dotfiles"

fresh() { rm -f "$DOTFILES_TOKENS_FILE"; }
enable() { mkdir -p "$TMP/cfg/dotfiles"; printf '%s\n' "$@" > "$TMP/cfg/dotfiles/modules.enabled"; } # IDS...
add() { printf '%s' "$2" | "$DF" var add "$1" >/dev/null 2>&1; } # KEY VALUE

. "$ROOT/lib/common.sh"; . "$ROOT/lib/tokens.sh"

test_var_roundtrip_special_chars() {
  fresh
  local v="a'b\"c\$d\\e f$(printf 'x%.0s' $(seq 1 200))"
  printf '%s' "$v" | "$DF" var add KEY >/dev/null 2>&1
  assert_eq "$v" "$( . "$DOTFILES_TOKENS_FILE"; printf %s "$KEY" )" "sourced value equals input"
  assert_eq "$v" "$(DOTFILES_ASSUME=yes "$DF" var show KEY 2>/dev/null)" "show prints the value"
  local w="n'ew\$v"
  printf '%s' "$w" | "$DF" var update KEY >/dev/null 2>&1
  assert_eq "$w" "$( . "$DOTFILES_TOKENS_FILE"; printf %s "$KEY" )" "updated value round-trips"
}

test_mask() {
  assert_eq "abcde…vwxyz" "$(df_mask abcdefghijklmnopqrstuvwxyz)" "long mask"
  assert_eq "(5 characters)" "$(df_mask short)" "short mask"
  assert_eq "(23 characters)" "$(df_mask abcdefghijklmnopqrstuvw)" "23 chars fully hidden"
}

test_add_existing_refused() {
  fresh; add K1 one
  printf '%s' two | "$DF" var add K1 >/dev/null 2>&1; assert_eq 1 $? "add existing -> 1"
  assert_eq one "$( . "$DOTFILES_TOKENS_FILE"; printf %s "$K1" )" "value kept"
}

test_update_missing_refused() {
  fresh
  printf '%s' two | "$DF" var update NOPE >/dev/null 2>&1; assert_eq 1 $? "update missing -> 1"
}

test_empty_refused() {
  fresh
  printf '' | "$DF" var add K1 >/dev/null 2>&1; assert_eq 1 $? "empty value -> 1"
}

test_invalid_key_refused() {
  printf '%s' v | "$DF" var add bad-key >/dev/null 2>&1; assert_eq 2 $? "bad key -> 2"
}

test_file_mode_600() {
  fresh; add K1 one; assert_file_mode 600 "$DOTFILES_TOKENS_FILE"
  printf '%s' two | "$DF" var update K1 >/dev/null 2>&1; assert_file_mode 600 "$DOTFILES_TOKENS_FILE"
}

test_delete_needs_confirm() {
  fresh; add K1 one; add K2 two
  DOTFILES_ASSUME=no "$DF" var delete K1 >/dev/null 2>&1
  assert_contains "$("$DF" var list)" "K1" "kept without confirmation"
  DOTFILES_ASSUME=yes "$DF" var delete K1 >/dev/null 2>&1
  assert_not_contains "$("$DF" var list)" "K1" "deleted when confirmed"
  assert_contains "$("$DF" var list)" "K2" "other key untouched"
}

test_show_needs_confirm() {
  fresh; add K1 secretvalue
  assert_not_contains "$(DOTFILES_ASSUME=no "$DF" var show K1 2>&1)" secretvalue "show refused"
  assert_not_contains "$("$DF" var list)" secretvalue "list masks"
}

test_sync_creates_and_completes() {
  fresh; enable source:mantis
  "$DF" var sync >/dev/null 2>&1
  local k; for k in MANTIS_URL MANTIS_TOKEN HF_TOKEN; do assert_contains "$(cat "$DOTFILES_TOKENS_FILE")" "export $k=" "created has $k"; done
  assert_file_mode 600 "$DOTFILES_TOKENS_FILE"
  fresh; add HF_TOKEN mytoken1
  "$DF" var sync >/dev/null 2>&1
  assert_eq mytoken1 "$( . "$DOTFILES_TOKENS_FILE"; printf %s "$HF_TOKEN" )" "existing value kept"
  assert_contains "$(cat "$DOTFILES_TOKENS_FILE")" "export MANTIS_TOKEN=" "gains MANTIS_TOKEN"
  assert_contains "$(cat "$DOTFILES_TOKENS_FILE")" "API tokens" "gains example comments"
}

test_sync_detects_leak() {
  fresh
  local repo="$TMP/leakrepo" out rc
  mkdir -p "$repo"; git -C "$repo" init -q; cp "$ROOT/tokens.example" "$repo/"
  printf 'LEAKED-value-123\n' > "$repo/old.txt"
  git -C "$repo" add . && git -C "$repo" commit -qm c1 && git -C "$repo" rm -q old.txt && git -C "$repo" commit -qm c2
  add HF_TOKEN LEAKED-value-123
  out=$(DOTFILES_DIR="$repo" "$DF" var sync 2>&1); rc=$?
  assert_eq 3 "$rc" "leak -> 3"
  assert_contains "$out" "HF_TOKEN: value found in the repository" "names the key"
  assert_not_contains "$out" "LEAKED-value-123" "value not printed"
  fresh; add HF_TOKEN other-value-999
  DOTFILES_DIR="$repo" "$DF" var sync >/dev/null 2>&1; assert_eq 0 $? "clean -> 0"
}

test_add_after_missing_final_newline() {
  fresh
  ( umask 077; printf "export A_KEY='x'" > "$DOTFILES_TOKENS_FILE" )
  add B_KEY y
  assert_eq "x|y" "$( . "$DOTFILES_TOKENS_FILE"; printf '%s|%s' "$A_KEY" "$B_KEY" )" "both values intact"
}

test_sync_skips_public_and_short_values() {
  fresh
  local repo="$TMP/pubrepo" out rc
  mkdir -p "$repo"; git -C "$repo" init -q; cp "$ROOT/tokens.example" "$repo/"
  printf 'https://mantis.example.org\nshort1\n' > "$repo/old.txt"
  git -C "$repo" add . && git -C "$repo" commit -qm c1
  add MANTIS_URL https://mantis.example.org; add HF_TOKEN short1
  out=$(DOTFILES_DIR="$repo" "$DF" var sync 2>&1); rc=$?
  assert_eq 0 "$rc" "public key and short value are not leaks"
  assert_not_contains "$out" "compromise" "no false alarm"
}

# A disabled (commented) key, whose value holds a single quote.
off_file() { ( umask 077; printf "%s\n" "export HF_TOKEN='on'" "# dotfiles:off export MANTIS_TOKEN='se'\\''cret-value-1'" > "$DOTFILES_TOKENS_FILE" ); }

test_disabled_key_list_show_update_add_delete() {
  local out
  off_file
  out=$("$DF" var list)
  assert_contains "$out" "MANTIS_TOKEN  (disabled)" "list: disabled, no value"
  assert_contains "$out" "HF_TOKEN  (2 characters)" "list: active key as before"
  assert_eq "se'cret-value-1" "$(MANTIS_TOKEN=from-env DOTFILES_ASSUME=yes "$DF" var show MANTIS_TOKEN 2>/dev/null)" "show works on a disabled key"
  printf 'new1' | "$DF" var update MANTIS_TOKEN >/dev/null 2>&1; assert_eq 0 $? "update a disabled key"
  assert_contains "$(cat "$DOTFILES_TOKENS_FILE")" "
export MANTIS_TOKEN='new1'" "update writes it active"
  assert_not_contains "$(cat "$DOTFILES_TOKENS_FILE")" "dotfiles:off" "update leaves no commented copy"
  off_file; printf 'new2' | "$DF" var add MANTIS_TOKEN >/dev/null 2>&1; assert_eq 0 $? "add a disabled key"
  assert_eq "new2 1" "$( . "$DOTFILES_TOKENS_FILE"; printf %s "$MANTIS_TOKEN" ) $(grep -c MANTIS_TOKEN "$DOTFILES_TOKENS_FILE")" "add writes it active, once"
  assert_file_mode 600 "$DOTFILES_TOKENS_FILE"
  off_file; DOTFILES_ASSUME=yes "$DF" var delete MANTIS_TOKEN >/dev/null 2>&1; assert_eq 0 $? "delete a disabled key"
  assert_eq "export HF_TOKEN='on'" "$(cat "$DOTFILES_TOKENS_FILE")" "delete removes the line only"
}

test_sync_follows_modules() {
  local out before
  fresh; enable omz:git
  "$DF" var sync >/dev/null 2>&1
  out=$(cat "$DOTFILES_TOKENS_FILE")
  assert_contains "$out" "export HF_TOKEN=" "key without a module always added"
  assert_not_contains "$out" "MANTIS_" "keys of a disabled module not added"
  off_file; before=$(cat "$DOTFILES_TOKENS_FILE"); enable source:mantis
  out=$("$DF" var sync 2>&1)
  assert_not_contains "$out" "Added: MANTIS_TOKEN" "disabled key counts as present"
  assert_not_contains "$out" "MANTIS_TOKEN: empty" "disabled key not reported empty"
  assert_contains "$(cat "$DOTFILES_TOKENS_FILE")" "$before" "disabled line untouched"
  enable source:mantis-release; fresh; "$DF" var sync >/dev/null 2>&1
  assert_contains "$(cat "$DOTFILES_TOKENS_FILE")" "export MANTIS_URL=''" "old module id still wants its keys"
}

test_sync_leak_checks_disabled_values() {
  local repo="$TMP/offrepo" out rc
  mkdir -p "$repo"; git -C "$repo" init -q; cp "$ROOT/tokens.example" "$repo/"
  printf "se'cret-value-1\n" > "$repo/old.txt"; git -C "$repo" add . && git -C "$repo" commit -qm c1
  off_file
  out=$(DOTFILES_DIR="$repo" "$DF" var sync 2>&1); rc=$?
  assert_eq 3 "$rc" "leaked disabled value -> 3"
  assert_contains "$out" "MANTIS_TOKEN: value found in the repository" "names the disabled key"
  assert_not_contains "$out" "cret-value" "value not printed"
}

# big_file: more than `ulimit -f 1` lets a process write.
big_file() { ( umask 077; { printf '# %s\n' $(seq 1 900); printf "export HF_TOKEN='secret-hf-1'\nexport MANTIS_URL='https://mantis.example.com'\n"; } > "$DOTFILES_TOKENS_FILE" ); }
# check_failed MSG SETUP CMD...: CMD, after SETUP in the same subshell, fails and leaves the file alone.
check_failed() {
  local msg=$1 setup=$2 before out rc; shift 2
  before=$(cat "$DOTFILES_TOKENS_FILE")
  out=$( eval "$setup"; "$@" 2>&1 <<<"typed-secret-1" ); rc=$?
  [ "$rc" -ne 0 ] && _t_pass || _t_fail "$msg: non-zero exit"
  assert_eq "$before" "$(cat "$DOTFILES_TOKENS_FILE")" "$msg: file unchanged"
  assert_contains "$out" "left as it was" "$msg: says so"
  assert_not_contains "$out" "✓" "$msg: no success line"
  assert_not_contains "$out" "secret" "$msg: no value printed"
  assert_eq "tokens" "$(cd "$TMP" && ls -d tokens*)" "$msg: no temporary file left"
}

test_failed_write_keeps_the_file() {
  local d="$TMP/stub" c
  fresh; enable source:mantis; big_file; export DOTFILES_ASSUME=yes
  check_failed "full disk, update" 'ulimit -f 1' "$DF" var update HF_TOKEN
  check_failed "full disk, add" 'ulimit -f 1' "$DF" var add NEW_KEY
  check_failed "full disk, delete" 'ulimit -f 1' "$DF" var delete HF_TOKEN
  check_failed "full disk, sync" 'ulimit -f 1' "$DF" var sync
  check_failed "full disk reported as an error" 'trap "" XFSZ; ulimit -f 1' "$DF" var update HF_TOKEN
  for c in mv chmod; do
    mkdir -p "$d"; printf '#!/bin/sh\nexit 1\n' > "$d/$c"; chmod +x "$d/$c"
    check_failed "$c fails, update" 'PATH="$TMP/stub:$PATH"' "$DF" var update HF_TOKEN
    check_failed "$c fails, add" 'PATH="$TMP/stub:$PATH"' "$DF" var add NEW_KEY
    rm -rf "$d"
  done
  unset DOTFILES_ASSUME
}

test_leading_blanks() {
  local out
  fresh; enable source:mantis
  ( umask 077; printf "  export MANTIS_URL='u'\n\texport MANTIS_TOKEN='one'\n# dotfiles:off   export HF_TOKEN='off'\n" > "$DOTFILES_TOKENS_FILE" )
  out=$("$DF" var sync 2>&1); assert_not_contains "$out" "Added" "indented keys count as present"
  assert_contains "$("$DF" var list)" "HF_TOKEN  (disabled)" "indented then disabled: listed"
  assert_eq off "$(DOTFILES_ASSUME=yes "$DF" var show HF_TOKEN 2>/dev/null)" "its value is readable"
  printf two | "$DF" var update MANTIS_TOKEN >/dev/null 2>&1
  assert_eq "  export MANTIS_URL='u'
export MANTIS_TOKEN='two'
# dotfiles:off   export HF_TOKEN='off'" "$(cat "$DOTFILES_TOKENS_FILE")" "update replaces the indented line"
}

test_sync_never_hides_a_value_set_another_way() {
  local out
  fresh; enable source:mantis
  ( umask 077; printf "MANTIS_TOKEN='other-form-1'; export MANTIS_TOKEN\n" > "$DOTFILES_TOKENS_FILE" )
  out=$(MANTIS_URL=only-in-env "$DF" var sync 2>&1)
  assert_eq other-form-1 "$( . "$DOTFILES_TOKENS_FILE"; printf %s "$MANTIS_TOKEN" )" "value kept"
  assert_not_contains "$(cat "$DOTFILES_TOKENS_FILE")" "export MANTIS_TOKEN=''" "no empty line appended"
  assert_contains "$out" "MANTIS_TOKEN already has a value" "warns"; assert_not_contains "$out" "other-form-1" "value not printed"
  assert_contains "$(cat "$DOTFILES_TOKENS_FILE")" "export MANTIS_URL=''" "the caller's environment does not count"
}

test_symlinked_token_file() {
  local t="$TMP/vault/real-tokens" DOTFILES_TOKENS_FILE="$TMP/link"
  export DOTFILES_TOKENS_FILE; mkdir -p "$TMP/vault"; ( umask 077; printf "export K1='one'\n" > "$t" ); ln -s vault/real-tokens "$TMP/link"
  printf two | "$DF" var update K1 >/dev/null 2>&1; printf three | "$DF" var add K2 >/dev/null 2>&1
  assert_eq vault/real-tokens "$(readlink "$TMP/link")" "still a link"
  assert_eq "export K1='two'
export K2='three'" "$(cat "$t")" "target rewritten"; assert_file_mode 600 "$t"
  assert_eq real-tokens "$(ls "$TMP/vault")" "no temporary file left"
  rm -rf "$TMP/link" "$TMP/vault"
}

test_empty_value_is_translated() {
  fresh; ( umask 077; echo "export K1=''" > "$DOTFILES_TOKENS_FILE" )
  assert_eq "K1  (empty)" "$("$DF" var list)" "English"; assert_eq "K1  (vide)" "$(DOTFILES_LANG=fr "$DF" var list)" "French"
}

run_tests
