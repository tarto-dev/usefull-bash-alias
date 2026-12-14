#!/usr/bin/env bash
here=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$here")
. "$here/assert.sh"

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"; mkdir -p "$HOME"
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset DOTFILES_ASSUME

unset DOTFILES_DIR DOTFILES_TOKENS_FILE XDG_CONFIG_HOME XDG_STATE_HOME
. "$ROOT/lib/common.sh"

test_semver() {
  df_semver_gt v1.10.0 v1.9.3; assert_eq 0 $? "1.10.0 > 1.9.3"
  df_semver_gt 1.2.0 1.2.0; assert_eq 1 $? "equal is not greater"
  df_semver_gt v2.0.0 v10.0.0; assert_eq 1 $? "2 < 10"
  df_semver_gt 1.0.09 1.0.8; assert_eq 0 $? "leading zeros are decimal"
}

test_os() {
  assert_eq macos "$(DOTFILES_UNAME=Darwin df_os)" "darwin"
  echo "5.15.0-microsoft-standard-WSL2" > "$TMP/wsl"
  echo "Linux version 6.1.0-generic" > "$TMP/plain"
  assert_eq wsl "$(DOTFILES_UNAME=Linux DOTFILES_PROC_VERSION=$TMP/wsl df_os)" "wsl"
  assert_eq linux "$(DOTFILES_UNAME=Linux DOTFILES_PROC_VERSION=$TMP/plain df_os)" "linux"
  assert_eq linux "$(DOTFILES_UNAME=Linux DOTFILES_PROC_VERSION=$TMP/missing df_os)" "linux without /proc/version"
}

test_pkg_manager() {
  case "$(df_pkg_manager)" in brew|apt|dnf|pacman|none) _t_pass ;; *) _t_fail "pkg manager value" ;; esac
  assert_eq none "$(PATH=/nonexistent df_pkg_manager)" "no manager on empty PATH"
}

test_confirm() {
  df_confirm q y </dev/null; assert_eq 1 $? "no tty -> 1"
  DOTFILES_ASSUME=yes df_confirm q n </dev/null; assert_eq 0 $? "assume yes"
  DOTFILES_ASSUME=no df_confirm q y </dev/null; assert_eq 1 $? "assume no"
}

test_messages() {
  assert_eq "" "$(df_warn w 2>/dev/null)$(df_err e 2>/dev/null)" "warn/err write nothing to stdout"
  assert_contains "$(df_err boom 2>&1 >/dev/null)" "boom" "err goes to stderr"
}

test_paths() {
  assert_eq "$HOME/.dotfiles" "$DF_DIR" "DF_DIR default"
  assert_eq "$HOME/.config/dotfiles" "$DF_CONFIG" "DF_CONFIG default"
  assert_eq "$HOME/.local/state/dotfiles" "$DF_STATE" "DF_STATE default"
  assert_eq "$HOME/.dotfiles-tokens" "$DF_TOKENS" "DF_TOKENS default"
}

test_cli() {
  assert_status 2 "unknown command" -- "$ROOT/bin/dotfiles" nope
  assert_status 0 "help" -- "$ROOT/bin/dotfiles" help
  assert_contains "$("$ROOT/bin/dotfiles" help)" "rollback" "help lists rollback"
  assert_contains "$("$ROOT/bin/dotfiles" nope 2>&1)" "help" "usage hint on stderr"
}

run_tests
