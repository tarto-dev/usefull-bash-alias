#!/usr/bin/env bash
here=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$here")
. "$here/assert.sh"

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset DOTFILES_ASSUME DOTFILES_TOKENS_FILE
W="$TMP/w"
export HOME="$W/home" XDG_CONFIG_HOME="$W/cfg" XDG_STATE_HOME="$W/state" DOTFILES_DIR="$W/df" SHELL=/bin/bash
DF="$W/df"; CFG="$W/cfg/dotfiles"; ST="$W/state/dotfiles"

# fresh: throwaway HOME with a copy of the CLI as DF_DIR (uninstall may delete it), both links
# into it, the per-machine files, a tokens file, config and an update backup.
fresh() {
  rm -rf "$W"; mkdir -p "$HOME" "$DF" "$CFG" "$ST/backups/20261214-093000"
  cp -R "$ROOT/bin" "$ROOT/lib" "$ROOT/zsh" "$ROOT/git" "$ROOT/.gitignore" "$DF/"
  git -c init.defaultBranch=master init -q "$DF" && git -C "$DF" add -A && git -C "$DF" commit -qm initial
  ln -s "$DF/zsh/.zshrc" "$HOME/.zshrc"; ln -s "$DF/git/.gitconfig" "$HOME/.gitconfig"
  echo local > "$HOME/.zshrc.local"; echo local > "$HOME/.gitconfig.local"
  echo "export K=v" > "$HOME/.dotfiles-tokens"
  echo omz:git > "$CFG/modules.enabled"
}

# un ANSWERS...: run df_cmd_uninstall as if on a terminal, answering each confirmation in turn.
# The running repo is $DF unless UN_ROOT says otherwise (bin/dotfiles sets DF_ROOT itself).
un() {
  ( for f in "$DF"/lib/*.sh; do . "$f"; done
    DF_ROOT=${UN_ROOT:-$DF}
    df_is_tty() { return 0; }
    _ans="$*"
    df_confirm() { local a=${_ans%% *}; _ans=${_ans#"$a"}; _ans=${_ans# }; [ "$a" = yes ]; }
    df_cmd_uninstall ) 2>&1
}

test_refuses_without_tty() {
  fresh
  local out rc
  out=$("$DF/bin/dotfiles" uninstall </dev/null 2>&1); rc=$?
  assert_eq 1 "$rc" "exit 1 without a tty"
  assert_contains "$out" "DOTFILES_ASSUME=yes" "names the variable to pass"
  assert_eq "$DF/zsh/.zshrc" "$(readlink "$HOME/.zshrc")" "zshrc link untouched"
  [ -d "$DF" ] && _t_pass || _t_fail "DF_DIR untouched"
}

test_first_no_changes_nothing() {
  fresh
  local out; out=$(un no)
  assert_contains "$out" "rien n'a été modifié" "cancel announced"
  assert_eq "$DF/git/.gitconfig" "$(readlink "$HOME/.gitconfig")" "gitconfig link untouched"
}

test_removes_links_and_restores_backups() {
  fresh
  mkdir -p "$HOME/.dotfiles_backup_20250101_000000" "$HOME/.dotfiles_backup_20260101_000000"
  echo older > "$HOME/.dotfiles_backup_20250101_000000/.zshrc"
  echo old-zsh > "$HOME/.dotfiles_backup_20260101_000000/.zshrc"
  echo old-bash > "$HOME/.dotfiles_backup_20260101_000000/.bashrc"
  echo bak1 > "$HOME/.gitconfig.bak-20260101-000000"; echo bak2 > "$HOME/.gitconfig.bak-20260202-000000"
  local out; out=$(un yes no)
  [ ! -L "$HOME/.zshrc" ] && _t_pass || _t_fail "zshrc link removed"
  assert_eq old-zsh "$(cat "$HOME/.zshrc")" "zshrc restored from the latest backup dir"
  assert_eq bak2 "$(cat "$HOME/.gitconfig")" "gitconfig restored from the newest .bak-"
  assert_eq old-bash "$(cat "$HOME/.bashrc")" "absent bashrc restored"
  assert_contains "$out" "restauré" "restores reported"
  assert_eq old-zsh "$(cat "$HOME/.dotfiles_backup_20260101_000000/.zshrc")" "backup copied, not moved"
  assert_eq bak2 "$(cat "$HOME/.gitconfig.bak-20260202-000000")" ".bak- copied, not moved"
  assert_not_contains "$out" "assistant" "no first-run warning when zshrc is back"
}

test_foreign_zshrc_kept() {
  fresh
  rm "$HOME/.zshrc"; echo mine > "$HOME/.zshrc"
  rm "$HOME/.gitconfig"; ln -s "$TMP/elsewhere" "$HOME/.gitconfig"
  mkdir -p "$HOME/.dotfiles_backup_20260101_000000"; echo old > "$HOME/.dotfiles_backup_20260101_000000/.zshrc"
  local out; out=$(un yes no)
  assert_eq mine "$(cat "$HOME/.zshrc")" "foreign zshrc kept, not overwritten"
  assert_eq "$TMP/elsewhere" "$(readlink "$HOME/.gitconfig")" "foreign gitconfig link kept"
  assert_contains "$out" "$HOME/.zshrc n'est pas un lien vers les dotfiles" "foreign file reported"
}

test_no_overwrite_on_restore() {
  fresh
  echo current > "$HOME/.bashrc"
  mkdir -p "$HOME/.dotfiles_backup_20260101_000000"; echo old > "$HOME/.dotfiles_backup_20260101_000000/.bashrc"
  local out; out=$(un yes no)
  assert_eq current "$(cat "$HOME/.bashrc")" "existing bashrc kept"
  assert_eq old "$(cat "$HOME/.dotfiles_backup_20260101_000000/.bashrc")" "backup left in place"
  assert_contains "$out" "$HOME/.bashrc existe déjà" "skip reported"
}

test_keeps_tokens_and_local_files() {
  fresh
  mkdir -p "$HOME/.dotfiles_backup_20260101_000000"
  local out; out=$(un yes yes)
  local f
  for f in .dotfiles-tokens .zshrc.local .gitconfig.local .dotfiles_backup_20260101_000000; do
    [ -e "$HOME/$f" ] && _t_pass || _t_fail "$f kept"
    assert_contains "$out" "$HOME/$f" "$f listed"
  done
}

test_second_no_keeps_dirs() {
  fresh
  local out; out=$(un yes no)
  [ -d "$DF" ] && [ -d "$CFG" ] && [ -d "$ST" ] && _t_pass || _t_fail "DF_DIR, DF_CONFIG, DF_STATE kept"
  assert_contains "$out" "sauvegardes des mises à jour" "state contents explained"
  assert_contains "$out" "assistant" "first-run warning when zshrc ends up absent"
  assert_eq "Ouvrez un nouveau terminal." "$(printf '%s\n' "$out" | tail -n1)" "last line"
}

test_yes_deletes_dirs_via_cli() {
  fresh
  local out rc
  out=$(DOTFILES_ASSUME=yes SHELL=/bin/zsh "$DF/bin/dotfiles" uninstall </dev/null 2>&1); rc=$?
  assert_eq 0 "$rc" "exit 0"
  [ ! -e "$DF" ] && [ ! -e "$CFG" ] && [ ! -e "$ST" ] && _t_pass || _t_fail "DF_DIR, DF_CONFIG, DF_STATE deleted"
  [ ! -e "$HOME/.zshrc" ] && [ ! -e "$HOME/.gitconfig" ] && _t_pass || _t_fail "links removed"
  assert_contains "$out" "chsh -s /bin/bash" "login shell hint"
  assert_eq "Ouvrez un nouveau terminal." "$(printf '%s\n' "$out" | tail -n1)" "last line"
}

test_refuses_to_delete_non_git_dir() {
  fresh
  rm -rf "$DF/.git"
  un yes yes >/dev/null
  [ -d "$DF" ] && [ -d "$CFG" ] && _t_pass || _t_fail "nothing deleted when DF_DIR is not a git checkout"
}

# Each file comes from the newest backup dir that holds it (install.sh run twice).
test_restore_per_file_newest_dir() {
  fresh
  mkdir -p "$HOME/.dotfiles_backup_20250101_100000" "$HOME/.dotfiles_backup_20260301_100000"
  echo ORIG-ZSHRC > "$HOME/.dotfiles_backup_20250101_100000/.zshrc"
  echo ORIG-BASHRC > "$HOME/.dotfiles_backup_20250101_100000/.bashrc"
  echo nvm > "$HOME/.dotfiles_backup_20260301_100000/.bash_profile"
  echo B > "$HOME/.gitconfig.bak-20260101-000000"
  un yes no >/dev/null
  assert_eq ORIG-ZSHRC "$(cat "$HOME/.zshrc")" "zshrc from the older dir"
  assert_eq ORIG-BASHRC "$(cat "$HOME/.bashrc")" "bashrc from the older dir"
  assert_eq nvm "$(cat "$HOME/.bash_profile")" "bash_profile from the newer dir"
  assert_eq B "$(cat "$HOME/.gitconfig")" ".bak- when no dir holds the file"
}

test_backup_globs_need_a_stamp() {
  fresh
  mkdir -p "$HOME/.dotfiles_backup_20260101_000000" "$HOME/.dotfiles_backup_manual"
  echo Z > "$HOME/.dotfiles_backup_20260101_000000/.zshrc"; echo M > "$HOME/.dotfiles_backup_manual/.zshrc"
  echo notadir > "$HOME/.dotfiles_backup_2027"
  echo G > "$HOME/.gitconfig.bak-20260101-000000"; echo junk > "$HOME/.gitconfig.bak-zzz"
  un yes no >/dev/null
  assert_eq Z "$(cat "$HOME/.zshrc")" "dotfiles_backup_<name> without a stamp ignored"
  assert_eq G "$(cat "$HOME/.gitconfig")" ".bak-<name> without a stamp ignored"
}

test_backup_link_into_dotfiles_not_restored() {
  fresh
  mkdir -p "$HOME/.dotfiles_backup_20260101_000000"
  ln -s "$DF/zsh/.zshrc" "$HOME/.dotfiles_backup_20260101_000000/.zshrc"
  local out; out=$(un yes yes)
  [ ! -e "$HOME/.zshrc" ] && [ ! -L "$HOME/.zshrc" ] && _t_pass || _t_fail "link into DF_DIR not restored"
  assert_contains "$out" "lien vers les dotfiles : non restauré" "skip reported"
  assert_contains "$out" "assistant" "first-run warning"
}

test_dangling_zshrc_warns() {
  fresh
  rm "$HOME/.zshrc"; ln -s "$TMP/missing" "$HOME/.zshrc"
  local out; out=$(un yes no)
  assert_contains "$out" "assistant" "first-run warning on a dangling ~/.zshrc"
}

test_warns_unpushed_and_stash() {
  fresh
  echo change >> "$DF/zsh/.zshrc"; git -C "$DF" stash -q
  local out; out=$(un yes no)
  assert_contains "$out" "commits non poussés" "unpushed commits warned"
  assert_contains "$out" "stash" "stash warned"
}

test_ignored_files_listed_and_ssh_aliases_saved() {
  fresh
  mkdir -p "$DF/ssh"; echo "alias prod='ssh me@prod'" > "$DF/ssh/aliases.zsh"; echo n > "$DF/notes.txt"
  local out; out=$(un yes yes)
  assert_contains "$out" "notes.txt" "untracked file listed before deletion"
  assert_eq "alias prod='ssh me@prod'" "$(cat "$HOME/.dotfiles-ssh-aliases.zsh" 2>/dev/null)" "ssh aliases saved"
  assert_contains "$out" "  $HOME/.dotfiles-ssh-aliases.zsh" "saved aliases listed as kept"
  [ ! -e "$DF" ] && _t_pass || _t_fail "DF_DIR deleted after the list was shown and confirmed"
}

test_ssh_aliases_never_overwritten() {
  fresh
  mkdir -p "$DF/ssh"; echo new > "$DF/ssh/aliases.zsh"; echo old > "$HOME/.dotfiles-ssh-aliases.zsh"
  local out; out=$(un yes yes)
  assert_eq old "$(cat "$HOME/.dotfiles-ssh-aliases.zsh")" "existing kept file not overwritten"
  [ -f "$DF/ssh/aliases.zsh" ] && _t_pass || _t_fail "DF_DIR kept when the aliases cannot be saved"
}

test_guard_resolves_paths() {
  fresh
  mkdir -p "$HOME/bin" "$HOME/lib" "$HOME/.git"; : > "$HOME/bin/dotfiles"; : > "$HOME/lib/uninstall.sh"
  DOTFILES_DIR="$HOME/" UN_ROOT="$HOME/" un yes yes >/dev/null
  [ -d "$HOME/.git" ] && _t_pass || _t_fail "HOME given as \$HOME/ is never deleted"
  DOTFILES_DIR="$TMP" UN_ROOT="$TMP" un yes yes >/dev/null
  [ -d "$TMP" ] && _t_pass || _t_fail "a dir without lib/uninstall.sh and .git is never deleted"
  UN_ROOT="$TMP/other" un yes yes >/dev/null
  [ -d "$DF" ] && _t_pass || _t_fail "DF_DIR other than the running repo is never deleted"
}

test_tokens_inside_deleted_dir_kept() {
  fresh
  echo "export K=v" > "$CFG/tokens"
  local out; out=$(DOTFILES_TOKENS_FILE="$CFG/tokens" un yes yes)
  assert_eq "export K=v" "$(cat "$CFG/tokens" 2>/dev/null)" "tokens inside DF_CONFIG kept"
  [ -d "$DF" ] && _t_pass || _t_fail "deletion step refused"
  assert_contains "$out" "$CFG/tokens" "reason names the file"
}

run_tests
