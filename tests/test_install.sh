#!/usr/bin/env bash
here=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$here")
. "$here/assert.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" DOTFILES_DIR="$ROOT" XDG_CONFIG_HOME="$TMP/cfg" XDG_STATE_HOME="$TMP/state"
mkdir -p "$HOME"
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset DOTFILES_ASSUME DOTFILES_TOKENS_FILE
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

# install.sh end to end in a throwaway HOME, against a local origin whose v1.0.0 tag is one commit
# behind master. Oh My Zsh is faked by its directory; no TTY, so nothing is asked.
test_fresh_install_lands_on_latest_tag() {
  local ih="$TMP/ih" seed="$TMP/iseed" origin="$TMP/iorigin.git" out d
  mkdir -p "$ih/.oh-my-zsh" "$seed"
  (cd "$ROOT" && git ls-files -co --exclude-standard | while read -r f; do [ -e "$f" ] && echo "$f"; done \
    | tar -cf - -T -) | tar -x -C "$seed"
  git -c init.defaultBranch=master init -q "$seed"
  git -C "$seed" add -A && git -C "$seed" commit -qm initial && git -C "$seed" tag -a v1.0.0 -m v1.0.0
  echo next > "$seed/NEXT"; git -C "$seed" add NEXT && git -C "$seed" commit -qm "unreleased"
  git clone -q --bare "$seed" "$origin"
  d="$ih/.dotfiles"
  inst() { HOME="$ih" DOTFILES_DIR="$d" DOTFILES_REPO_URL="file://$origin" bash "$ROOT/install.sh" </dev/null 2>&1; }

  out=$(inst)
  assert_eq "$(git -C "$seed" rev-parse 'v1.0.0^{commit}')" "$(git -C "$d" rev-parse HEAD)" "fresh clone at v1.0.0"
  assert_eq master "$(git -C "$d" symbolic-ref --short HEAD 2>/dev/null)" "branch still attached"
  assert_contains "$out" "Dotfiles at release v1.0.0" "release announced"

  git -C "$d" merge -q --ff-only origin/master
  out=$(inst)
  assert_eq "$(git -C "$seed" rev-parse master)" "$(git -C "$d" rev-parse HEAD)" "existing clone ahead of the tag is not moved back"
  assert_not_contains "$out" "at release" "no release claim when HEAD is not the tag"
}

run_tests
