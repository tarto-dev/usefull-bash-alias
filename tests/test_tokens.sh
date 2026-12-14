#!/usr/bin/env bash
here=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$here")
. "$here/assert.sh"

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"; mkdir -p "$HOME"
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset DOTFILES_ASSUME
export DOTFILES_DIR="$ROOT" DOTFILES_TOKENS_FILE="$TMP/tokens"
DF="$ROOT/bin/dotfiles"

fresh() { rm -f "$DOTFILES_TOKENS_FILE"; }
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
  assert_eq "(5 caractères)" "$(df_mask short)" "short mask"
  assert_eq "(23 caractères)" "$(df_mask abcdefghijklmnopqrstuvw)" "23 chars fully hidden"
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
  fresh
  "$DF" var sync >/dev/null 2>&1
  local k; for k in MANTIS_URL MANTIS_TOKEN HF_TOKEN; do assert_contains "$(cat "$DOTFILES_TOKENS_FILE")" "export $k=" "created has $k"; done
  assert_file_mode 600 "$DOTFILES_TOKENS_FILE"
  fresh; add HF_TOKEN mytoken1
  "$DF" var sync >/dev/null 2>&1
  assert_eq mytoken1 "$( . "$DOTFILES_TOKENS_FILE"; printf %s "$HF_TOKEN" )" "existing value kept"
  assert_contains "$(cat "$DOTFILES_TOKENS_FILE")" "export MANTIS_TOKEN=" "gains MANTIS_TOKEN"
  assert_contains "$(cat "$DOTFILES_TOKENS_FILE")" "Jetons API" "gains example comments"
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
  assert_contains "$out" "HF_TOKEN : valeur présente dans le dépôt" "names the key"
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

run_tests
