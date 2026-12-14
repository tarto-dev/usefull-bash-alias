#!/usr/bin/env bash
here=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$here")
. "$here/assert.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" DOTFILES_DIR="$ROOT" XDG_CONFIG_HOME="$TMP/cfg" XDG_STATE_HOME="$TMP/state"
mkdir -p "$HOME"
for f in "$ROOT"/lib/*.sh; do . "$f"; done

test_link_creates_symlinks() {
  df_link 2>/dev/null
  assert_eq "$ROOT/zsh/.zshrc" "$(readlink "$HOME/.zshrc")" "zshrc linked"
  assert_eq "$ROOT/git/.gitconfig" "$(readlink "$HOME/.gitconfig")" "gitconfig linked"
}

test_link_moves_real_file_aside() {
  rm -f "$HOME/.zshrc" "$HOME/.gitconfig"; rm -f "$HOME"/.*.bak-*
  echo mine > "$HOME/.zshrc"; echo mygit > "$HOME/.gitconfig"
  local err; err=$(df_link 2>&1 >/dev/null)
  assert_eq "$ROOT/zsh/.zshrc" "$(readlink "$HOME/.zshrc")" "real zshrc replaced by link"
  assert_eq mine "$(cat "$HOME"/.zshrc.bak-*)" "real zshrc kept in .bak-"
  assert_eq mygit "$(cat "$HOME"/.gitconfig.bak-*)" "real gitconfig kept in .bak-"
  assert_contains "$err" ".bak-" "backup announced"
}

test_link_second_run_makes_no_backup() {
  rm -f "$HOME"/.*.bak-*
  df_link 2>/dev/null
  assert_eq 0 "$(ls -a "$HOME" | grep -c '\.bak-')" "no backup of an existing symlink"
}

test_local_files_header() {
  rm -f "$HOME/.zshrc.local"
  DOTFILES_DIR="$TMP/df" DF_DIR="$TMP/df" df_ensure_local_files
  assert_contains "$(cat "$HOME/.zshrc.local")" "not versioned" "zshrc.local header"
}

run_tests
