#!/usr/bin/env bash
here=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$here")
. "$here/assert.sh"

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"; mkdir -p "$HOME"
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset DOTFILES_ASSUME DOTFILES_TOKENS_FILE XDG_STATE_HOME ZSH_CUSTOM
export DOTFILES_DIR="$ROOT"
export XDG_CONFIG_HOME="$TMP/cfg"
export ZSH_CUSTOM="$TMP/omz-custom"
. "$ROOT/lib/common.sh"
. "$ROOT/lib/modules.sh"
. "$ROOT/lib/installers.sh"

reset_state() { rm -rf "$DF_CONFIG"; mkdir -p "$DF_CONFIG"; }
has_line() { printf '%s\n' "$1" | grep -qxF -- "$2"; }

test_manifest_parse() {
  assert_eq tool "$(df_module_field tool:delta type)" "delta type"
  assert_eq off "$(df_module_field tool:delta default)" "delta default"
  assert_eq all "$(df_module_field tool:delta os)" "delta os"
  assert_contains "$(df_module_field tool:lando target)" "hint=https://lando.dev" "lando hint"
  assert_contains "$(df_module_field omz:git description)" "git" "description"
}

test_os_filter() {
  assert_not_contains "$(DOTFILES_UNAME=Linux df_modules_available)" "source:aliases-macos" "no macos on linux"
  echo "5.15.0-microsoft-standard-WSL2" > "$TMP/wsl"
  local out; out=$(DOTFILES_UNAME=Linux DOTFILES_PROC_VERSION=$TMP/wsl df_modules_available)
  assert_contains "$out" "source:aliases-linux" "linux aliases on wsl"
  assert_eq omz:git "$(DOTFILES_UNAME=Darwin df_modules_available | head -n1)" "manifest order"
}

test_new_only() {
  reset_state
  df_modules_available | head -n3 > "$DF_CONFIG/modules.known"
  local out; out=$(df_modules_new)
  assert_not_contains "$out" "omz:git" "known excluded"
  assert_contains "$out" "tool:atuin" "unknown listed"
  assert_eq "$(( $(df_modules_available | wc -l) - 3 ))" "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" "count"
}

test_migrate_legacy() {
  reset_state
  df_modules_migrate
  local en; en=$(cat "$DF_CONFIG/modules.enabled")
  assert_contains "$en" "omz-ext:zsh-history-enquirer" "legacy history-enquirer"
  assert_contains "$en" "source:smart-commit" "legacy smart-commit"
  assert_not_contains "$en" "tool:atuin" "atuin is new"
  assert_eq "$en" "$(cat "$DF_CONFIG/modules.known")" "known == enabled"
  echo "tool:atuin" >> "$DF_CONFIG/modules.enabled"
  df_modules_migrate
  assert_contains "$(cat "$DF_CONFIG/modules.enabled")" "tool:atuin" "second call is a no-op"
  assert_not_contains "$(cat "$DF_CONFIG/modules.known")" "tool:atuin" "known untouched"
}

test_legacy_ids_command() {
  local out; out=$(DOTFILES_UNAME=Linux "$ROOT/bin/dotfiles" _legacy-ids)
  assert_contains "$out" "source:lc-release" "legacy id"
  assert_not_contains "$out" "source:aliases-macos" "os filtered"
  assert_not_contains "$out" "tool:atuin" "not legacy"
}

test_select_defaults() {
  reset_state
  df_modules_available | head -n2 > "$DF_CONFIG/modules.known"
  : > "$DF_CONFIG/modules.enabled"
  DOTFILES_ASSUME=defaults df_modules_select --new >/dev/null 2>&1
  local en kn; en=$(cat "$DF_CONFIG/modules.enabled"); kn=$(cat "$DF_CONFIG/modules.known")
  assert_contains "$en" "omz:bgnotify" "on default enabled"
  assert_not_contains "$en" "omz:docker" "off default not enabled"
  assert_not_contains "$en" "omz:git" "already known not touched"
  assert_eq "$(df_modules_available)" "$kn" "all shown marked known"
}

test_select_fallback_without_fzf() {
  reset_state
  mkdir -p "$TMP/nofzf"
  printf '#!/bin/sh\necho called >> "%s/fzf.log"\n' "$TMP" > "$TMP/nofzf/fzf"; chmod +x "$TMP/nofzf/fzf"
  rm -f "$TMP/fzf.log"
  # PATH without fzf dir: the fake is never reachable
  DOTFILES_ASSUME=yes df_modules_select --new >/dev/null 2>&1
  assert_eq "$(df_modules_available)" "$(cat "$DF_CONFIG/modules.enabled")" "all enabled with assume yes"
  assert_eq no "$([ -e "$TMP/fzf.log" ] && echo yes || echo no)" "fzf not invoked"
}

test_select_all_removes_unchosen() {
  reset_state
  printf 'omz:docker\ntool:gone-elsewhere\n' > "$DF_CONFIG/modules.enabled"
  DOTFILES_ASSUME=defaults df_modules_select --all >/dev/null 2>&1
  local en; en=$(cat "$DF_CONFIG/modules.enabled")
  assert_not_contains "$en" "omz:docker" "unchosen removed"
  assert_contains "$en" "tool:gone-elsewhere" "id outside the shown list kept"
  assert_contains "$en" "omz:git" "default added"
}

# Real fzf in a pty: press Enter (after DF_FZF_EXTRA bindings), results land in $OUT.
fzf_pty() { # EXTRA_BINDS
  DF_FZF_EXTRA=$1 ROOT=$ROOT python3 - <<'PY'
import os, pty, time, select
script = '. "$ROOT/lib/common.sh"; . "$ROOT/lib/modules.sh"; printf "a\\tA\\nb\\tB\\nc\\tC\\nd\\tD\\ne\\tE\\nf\\tF\\n" | _df_fzf_select 3 > "$OUT"'
pid, fd = pty.fork()
if pid == 0:
    os.execvp('bash', ['bash', '-c', script])
time.sleep(1.5); os.write(fd, b'\r')
end = time.time() + 5
while time.time() < end:
    r, _, _ = select.select([fd], [], [], 0.2)
    if r:
        try:
            if not os.read(fd, 4096): break
        except OSError: break
os.waitpid(pid, 0)
PY
}

test_select_fzf_real() {
  if ! command -v fzf >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
    echo "SKIP: test_select_fzf_real (fzf or python3 missing)"; return 0
  fi
  if ! _df_fzf_ok; then echo "SKIP: test_select_fzf_real (fzf < 0.45)"; return 0; fi
  export OUT="$TMP/fzf.out"
  : > "$OUT"; fzf_pty ""
  assert_eq "a b c" "$(cut -f1 "$OUT" | tr '\n' ' ' | sed 's/ $//')" "preselected defaults come back"
  : > "$OUT"; fzf_pty "+deselect-all"
  assert_eq "" "$(cat "$OUT")" "nothing selected + Enter returns nothing"
}

test_select_fzf_old_version_falls_back() {
  reset_state
  mkdir -p "$TMP/oldfzf"
  printf '#!/bin/sh\n[ "$1" = --version ] && { echo "0.35.0 (old)"; exit 0; }\necho called >> "%s/old.log"\n' "$TMP" > "$TMP/oldfzf/fzf"
  chmod +x "$TMP/oldfzf/fzf"; rm -f "$TMP/old.log"
  df_is_tty() { return 0; }
  PATH="$TMP/oldfzf:$PATH" df_modules_select --new >/dev/null 2>&1 </dev/null
  unset -f df_is_tty; . "$ROOT/lib/common.sh"
  assert_eq no "$([ -e "$TMP/old.log" ] && echo yes || echo no)" "old fzf never used for selection"
}

# Fake package managers recording calls; brew fails for 'thefuck'.
fake_env() {
  FB="$TMP/fakebin"; rm -rf "$FB"; mkdir -p "$FB"
  : > "$TMP/calls"
  printf '#!/bin/sh\necho "brew $*" >> "%s/calls"\ncase "$*" in *thefuck*) exit 1;; esac\nexit 0\n' "$TMP" > "$FB/brew"
  printf '#!/bin/sh\necho "apt-get $*" >> "%s/calls"\ncase "$*" in *thefuck*) exit 1;; esac\nexit 0\n' "$TMP" > "$FB/apt-get"
  printf '#!/bin/sh\necho "sudo $*" >> "%s/calls"\nexec "$@"\n' "$TMP" > "$FB/sudo"
  printf '#!/bin/sh\necho "git $*" >> "%s/calls"\nexit 0\n' "$TMP" > "$FB/git"
  chmod +x "$FB"/*
}

test_install_failure_continues() {
  fake_env
  local rc out
  out=$(PATH="$FB:/usr/bin:/bin" df_modules_install tool:thefuck tool:hyperfine tool:lando 2>&1); rc=$?
  assert_eq 1 "$rc" "one failure counted (lando skipped, not failed)"
  assert_contains "$out" "thefuck" "warning names the tool"
  assert_contains "$(cat "$TMP/calls")" "brew install hyperfine" "other install still runs"
  assert_contains "$out" "https://lando.dev" "hint printed for unpackaged tool"
  assert_not_contains "$(cat "$TMP/calls")" "lando" "no install attempted without key"
}

test_install_apt_uses_sudo() {
  fake_env; rm "$FB/brew"
  PATH="$FB:/usr/bin:/bin" df_modules_install tool:hyperfine >/dev/null 2>&1
  assert_contains "$(cat "$TMP/calls")" "apt-get install -y hyperfine" "apt path"
}

test_install_omz_ext() {
  fake_env
  PATH="$FB:/usr/bin:/bin" df_modules_install omz-ext:zsh-autosuggestions >/dev/null 2>&1
  assert_contains "$(cat "$TMP/calls")" "git clone --depth=1 https://github.com/zsh-users/zsh-autosuggestions $ZSH_CUSTOM/plugins/zsh-autosuggestions" "clone"
  mkdir -p "$ZSH_CUSTOM/plugins/zsh-autosuggestions"; : > "$TMP/calls"
  PATH="$FB:/usr/bin:/bin" df_modules_install omz-ext:zsh-autosuggestions >/dev/null 2>&1
  assert_eq "" "$(cat "$TMP/calls")" "already present: no clone"
}

test_check_reports_missing() {
  reset_state
  printf 'tool:hyperfine\nomz:git\n' > "$DF_CONFIG/modules.enabled"
  local out rc
  out=$(PATH="/usr/bin:/bin" df_cmd_check 2>&1); rc=$?
  assert_contains "$out" "tool:hyperfine" "missing tool listed"
  assert_not_contains "$out" "omz:git" "omz modules not checked"
  assert_eq 1 "$rc" "non-zero when something is missing"
}

test_extract_not_in_manifest() {
  assert_not_contains "$(df_modules_available)" "omz:extract" "extract excluded"
}

run_tests
