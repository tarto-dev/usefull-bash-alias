#!/usr/bin/env bash
here=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$here")
. "$here/assert.sh"

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"; mkdir -p "$HOME"
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset DOTFILES_ASSUME DOTFILES_TOKENS_FILE XDG_STATE_HOME ZSH_CUSTOM ZSH
export DOTFILES_DIR="$ROOT" XDG_CONFIG_HOME="$TMP/cfg"
# Interactive shells start `dotfiles _check-bg`: keep it from fetching the real repo.
export DOTFILES_CHECK_INTERVAL=99999999999
CFG="$XDG_CONFIG_HOME/dotfiles"
mkdir -p "$CFG" "$HOME/.oh-my-zsh"
echo ': # stub oh-my-zsh' > "$HOME/.oh-my-zsh/oh-my-zsh.sh"
ln -s "$ROOT/zsh/.zshrc" "$HOME/.zshrc"

# plan ENABLED_IDS...: print the loader's arrays for the given enabled ids
plan() {
  printf '%s\n' "$@" > "$CFG/modules.enabled"
  zsh -c 'DF_DIR=$DOTFILES_DIR; DF_CONFIG=$XDG_CONFIG_HOME/dotfiles; source $DF_DIR/zsh/loader.zsh; _df_load_plan
    print -r -- "plugins=${plugins[*]}"; print -r -- "inits=${_df_inits[*]}"
    print -r -- "sources=${_df_sources[*]}"; print -r -- "theme=$_df_theme"'
}

test_loader_plan() {
  local out; out=$(plan omz-ext:zsh-syntax-highlighting omz:git tool:atuin script:p10k omz-ext:zsh-autosuggestions source:aliases-git)
  assert_contains "$out" "plugins=git zsh-autosuggestions zsh-syntax-highlighting" "plugins in manifest order, highlighting last"
  assert_contains "$out" "inits=$ROOT/zsh/init/atuin.zsh" "atuin init"
  assert_contains "$out" "sources=aliases/git.zsh" "repo-relative source"
  assert_contains "$out" "theme=powerlevel10k/powerlevel10k" "p10k theme"
}

test_loader_without_p10k() {
  assert_eq "theme=" "$(plan omz:git tool:fzf | tail -n1)" "empty theme"
}

test_loader_legacy_fallback() {
  rm -f "$CFG/modules.enabled"
  local out; out=$(zsh -c 'DF_DIR=$DOTFILES_DIR; DF_CONFIG=$XDG_CONFIG_HOME/dotfiles; source $DF_DIR/zsh/loader.zsh; _df_load_plan; print -r -- "${plugins[*]}|$_df_theme"')
  assert_contains "$out" "git urltools bgnotify zsh-autosuggestions zsh-history-enquirer zsh-syntax-highlighting|powerlevel10k" "legacy set when no enabled file"
}

test_noninteractive_zsh_is_silent() {
  local out rc start end
  printf '%s\n' omz:git tool:fzf tool:atuin script:welcome > "$CFG/modules.enabled"
  start=$(date +%s)
  out=$(zsh -c 'source ~/.zshrc; echo ok' </dev/null 2>&1); rc=$?
  end=$(date +%s)
  assert_eq ok "$out" "silent with enabled file"; assert_eq 0 "$rc" "exit 0"
  [ $((end - start)) -lt 2 ] && _t_pass || _t_fail "startup under 2s"
  rm -f "$CFG/modules.enabled"
  out=$(zsh -c 'source ~/.zshrc; echo ok' </dev/null 2>&1)
  assert_eq ok "$out" "silent with legacy fallback"
}

test_interactive_without_zle_is_silent() {
  local bin="$TMP/fakebin" out
  mkdir -p "$bin"
  printf '#!/bin/sh\necho "bindkey \"^R\" foo; setopt zle"\n' > "$bin/fzf"
  cp "$bin/fzf" "$bin/atuin"; chmod +x "$bin/fzf" "$bin/atuin"
  printf '%s\n' omz:git tool:fzf tool:atuin > "$CFG/modules.enabled"
  out=$(PATH="$bin:$PATH" zsh -i -c 'echo ok' </dev/null 2>&1)
  assert_eq ok "$out" "no zle noise in zsh -i -c"
}

test_wrapper_defined_and_aliases() {
  printf '%s\n' omz:git > "$CFG/modules.enabled"
  local out; out=$(zsh -c 'source ~/.zshrc; whence -w dotfiles; alias dotfiles-help dotfiles-update dotfiles-check dotfiles-install-requirements' </dev/null 2>&1)
  assert_contains "$out" "dotfiles: function" "wrapper function"
  assert_contains "$out" "dotfiles-help='dotfiles help'" "help alias"
  assert_contains "$out" "dotfiles-install-requirements='dotfiles modules'" "install alias"
}

test_no_hardcoded_secret() {
  ! grep -E 'MANTIS_TOKEN=|mantis.env' "$ROOT/zsh/.zshrc" >/dev/null && _t_pass || _t_fail "secret or mantis.env in .zshrc"
}

test_internal_commands_exist() {
  assert_status 0 "_check-bg within interval" -- "$ROOT/bin/dotfiles" _check-bg
  assert_eq "" "$("$ROOT/bin/dotfiles" _first-prompt </dev/null 2>&1)" "_first-prompt silent without tty"
}

run_tests
