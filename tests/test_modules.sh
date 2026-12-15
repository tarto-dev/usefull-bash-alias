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
. "$ROOT/lib/tokens.sh"

reset_state() { rm -rf "$DF_CONFIG"; mkdir -p "$DF_CONFIG"; }
has_line() { printf '%s\n' "$1" | grep -qxF -- "$2"; }

# The host may have the module tools or a package manager installed (hyperfine in /usr/bin, brew in
# /home/linuxbrew): tests run with $SYS, the system commands minus those, so results don't depend on it.
SYS="$TMP/sysbin"; mkdir -p "$SYS"
_skip=" $(grep -o '^tool:[^|]*' "$ROOT/modules.conf" | cut -d: -f2 | tr '\n' ' ') brew apt-get dnf pacman sudo "
for _f in /usr/bin/* /bin/*; do
  case "$_skip" in *" ${_f##*/} "*) continue ;; esac
  [ -e "$SYS/${_f##*/}" ] || ln -s "$_f" "$SYS/${_f##*/}"
done
export DF_BREW_CANDIDATES="$TMP/no-brew"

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
  DOTFILES_ASSUME=no df_modules_select --all >/dev/null 2>&1
  local en; en=$(cat "$DF_CONFIG/modules.enabled")
  assert_not_contains "$en" "omz:docker" "unchosen removed"
  assert_contains "$en" "tool:gone-elsewhere" "id outside the shown list kept"
  assert_not_contains "$en" "omz:git" "nothing added when everything is declined"
}

# State shared by the pre-check tests: omz:docker enabled (default off), omz:git known but disabled
# (default on), omz:bgnotify never seen (default on).
precheck_state() {
  reset_state
  printf 'omz:docker\n' > "$DF_CONFIG/modules.enabled"
  df_modules_available | grep -vxF omz:bgnotify > "$DF_CONFIG/modules.known"
}

test_select_all_keeps_current_choices() {
  precheck_state
  DOTFILES_ASSUME=defaults df_modules_select --all >/dev/null 2>&1
  local en; en=$(cat "$DF_CONFIG/modules.enabled")
  assert_contains "$en" "omz:docker" "enabled non-default module stays checked"
  assert_not_contains "$en" "omz:git" "disabled default stays unchecked"
  assert_contains "$en" "omz:bgnotify" "never-seen default-on module is pre-checked"
}

test_select_yn_defaults_follow_current_choices() {
  precheck_state
  # y/n fallback where the user presses Enter everywhere: the answer is the proposed default.
  ( df_is_tty() { return 0; }; _df_fzf_ok() { return 1; }; df_confirm() { [ "$2" = y ]; }
    df_modules_select --all >/dev/null 2>&1 )
  local en; en=$(cat "$DF_CONFIG/modules.enabled")
  assert_contains "$en" "omz:docker" "y/n: enabled module defaults to yes"
  assert_not_contains "$en" "omz:git" "y/n: disabled default defaults to no"
  assert_contains "$en" "omz:bgnotify" "y/n: never-seen default-on defaults to yes"
}

test_select_without_tty_changes_nothing() {
  local mode out rc
  for mode in --all --new; do
    reset_state
    printf 'omz:git\nomz:docker\n' > "$DF_CONFIG/modules.enabled"; printf 'omz:git\n' > "$DF_CONFIG/modules.known"
    out=$(df_modules_select "$mode" 2>&1 </dev/null); rc=$?
    assert_eq 1 "$rc" "no tty $mode: returns 1"
    assert_contains "$out" "DOTFILES_ASSUME=defaults accepts the preselection" "no tty $mode: names the variable"
    assert_eq "omz:git omz:docker" "$(tr '\n' ' ' < "$DF_CONFIG/modules.enabled" | sed 's/ $//')" "no tty $mode: enabled untouched"
    assert_eq "omz:git" "$(cat "$DF_CONFIG/modules.known")" "no tty $mode: known untouched"
  done
}

test_list_add_after_missing_final_newline() {
  reset_state
  printf 'omz:git' > "$DF_CONFIG/modules.enabled"
  _df_list_add "$DF_CONFIG/modules.enabled" omz:docker
  assert_eq "omz:git
omz:docker" "$(cat "$DF_CONFIG/modules.enabled")" "hand-edited file without final newline"
}

# Real fzf in a pty: run $PTY_SCRIPT (bash), wait for fzf to render its list, send $PTY_KEYS (python literal).
fzf_pty() {
  ROOT=$ROOT python3 - <<'PY'
import os, pty, time, select, fcntl, termios, struct
pid, fd = pty.fork()
if pid == 0:
    fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack('HHHH', 24, 80, 0, 0))
    os.execvp('bash', ['bash', '-c', os.environ['PTY_SCRIPT']])
seen = b''
def pump(until, timeout):
    global seen
    end = time.time() + timeout
    while time.time() < end and until not in seen:
        r, _, _ = select.select([fd], [], [], 0.2)
        if r:
            try:
                d = os.read(fd, 4096)
            except OSError:
                return
            if not d: return
            seen += d
pump(b'6/6', 15)      # match counter = list rendered
time.sleep(0.5)       # let the load bindings run
os.write(fd, eval(os.environ['PTY_KEYS']))
end = time.time() + 10
while time.time() < end and os.waitpid(pid, os.WNOHANG) == (0, 0):
    pump(b'\0never', 0.2)
PY
}

test_select_fzf_real() {
  if ! command -v fzf >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
    echo "SKIP: test_select_fzf_real (fzf or python3 missing)"; return 0
  fi
  if ! _df_fzf_ok; then echo "SKIP: test_select_fzf_real (fzf < 0.45)"; return 0; fi
  export OUT="$TMP/fzf.out" PTY_KEYS="b'\\r'"
  local lib='. "$ROOT/lib/common.sh"; . "$ROOT/lib/modules.sh"; printf "a\ta\nb\tb\nc\tc\nd\td\ne\te\nf\tf\n" | _df_fzf_select 3 > "$OUT"'
  export PTY_SCRIPT="$lib"
  : > "$OUT"; fzf_pty
  assert_eq "a b c" "$(cut -f1 "$OUT" | tr '\n' ' ' | sed 's/ $//')" "preselected defaults come back"
  : > "$OUT"; DF_FZF_EXTRA="+deselect-all" fzf_pty
  assert_eq "__NONE__" "$(cat "$OUT")" "nothing selected + Enter returns the none sentinel"
}

# df_modules_select through a real fzf, on a manifest whose defaults are non-adjacent.
sel_pty() { # MODE KEYS [EXTRA_BINDS]  (state in $DF_CONFIG of the child: $TMP/selcfg)
  export PTY_KEYS=$2 DF_FZF_EXTRA=${3:-} DOTFILES_DIR="$TMP/selrepo" XDG_CONFIG_HOME="$TMP/selcfg"
  export PTY_SCRIPT='. "$ROOT/lib/common.sh"; . "$ROOT/lib/installers.sh"; . "$ROOT/lib/modules.sh"; . "$ROOT/lib/tokens.sh"; df_modules_select '"$1"'; echo $? > "$TMP/sel.rc"'
  export TMP
  fzf_pty
  unset DF_FZF_EXTRA
}

sel_setup() {
  rm -rf "$TMP/selrepo" "$TMP/selcfg"; mkdir -p "$TMP/selrepo" "$TMP/selcfg/dotfiles"
  for i in 1 2 3 4 5 6; do
    d=off; [ $((i % 2)) -eq 0 ] && d=on
    echo "m$i|source|f$i.zsh|$d|all|Module $i"
  done > "$TMP/selrepo/modules.conf"
}

test_select_through_fzf() {
  command -v fzf >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1 && _df_fzf_ok || { echo "SKIP: test_select_through_fzf"; return 0; }
  local c="$TMP/selcfg/dotfiles"
  sel_setup; sel_pty --all "b'\\r'"
  assert_eq "m2 m4 m6" "$(tr '\n' ' ' < "$c/modules.enabled" | sed 's/ $//')" "non-adjacent defaults preselected after reordering"
  assert_eq 6 "$(wc -l < "$c/modules.known" | tr -d ' ')" "all shown ids known"

  sel_setup; printf 'm1\nm2\n' > "$c/modules.enabled"; printf 'm1\n' > "$c/modules.known"
  sel_pty --all "b'\\x1b'"
  assert_eq "m1 m2" "$(tr '\n' ' ' < "$c/modules.enabled" | sed 's/ $//')" "Esc leaves enabled untouched"
  assert_eq "m1" "$(cat "$c/modules.known")" "Esc leaves known untouched"
  assert_eq 1 "$(cat "$TMP/sel.rc")" "Esc returns non-zero"

  sel_setup; printf 'm1\nm2\n' > "$c/modules.enabled"; printf 'm1\nm2\nm3\nm4\nm5\n' > "$c/modules.known"
  sel_pty --all "b'\\r'"
  assert_eq "m1 m2 m6" "$(tr '\n' ' ' < "$c/modules.enabled" | sed 's/ $//')" "Enter keeps current choices, pre-checks only unseen defaults"

  sel_setup; printf 'm1\nm2\n' > "$c/modules.enabled"
  sel_pty --all "b'\\r'" "+deselect-all"
  assert_eq "" "$(cat "$c/modules.enabled")" "explicit none disables the shown ids"
  assert_eq 6 "$(wc -l < "$c/modules.known" | tr -d ' ')" "explicit none still marks them known"
  assert_eq 0 "$(cat "$TMP/sel.rc")" "explicit none returns 0"
  unset DOTFILES_DIR XDG_CONFIG_HOME
  export DOTFILES_DIR="$ROOT" XDG_CONFIG_HOME="$TMP/cfg"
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
  out=$(PATH="$FB:$SYS" df_modules_install tool:thefuck tool:hyperfine tool:lando 2>&1); rc=$?
  assert_eq 1 "$rc" "one failure counted (lando skipped, not failed)"
  assert_contains "$out" "thefuck" "warning names the tool"
  assert_contains "$(cat "$TMP/calls")" "brew install hyperfine" "other install still runs"
  assert_contains "$out" "https://lando.dev" "hint printed for unpackaged tool"
  assert_not_contains "$(cat "$TMP/calls")" "lando" "no install attempted without key"
}

test_install_apt_uses_sudo() {
  fake_env; rm "$FB/brew"
  PATH="$FB:$SYS" df_modules_install tool:hyperfine >/dev/null 2>&1
  assert_contains "$(cat "$TMP/calls")" "apt-get install -y hyperfine" "apt path"
}

test_install_apt_updates_once_before_first_install() {
  fake_env; rm "$FB/brew"; _DF_APT_UPDATED=
  PATH="$FB:$SYS" df_modules_install tool:hyperfine tool:fzf tool:zoxide >/dev/null 2>&1
  local calls; calls=$(grep '^apt-get' "$TMP/calls")
  assert_eq 1 "$(printf '%s\n' "$calls" | grep -c 'apt-get update')" "apt-get update exactly once"
  assert_contains "$(printf '%s\n' "$calls" | head -n1)" "apt-get update" "update precedes the first install"
  assert_eq 3 "$(printf '%s\n' "$calls" | grep -c 'apt-get install')" "three installs"
}

test_install_omz_ext() {
  fake_env
  PATH="$FB:$SYS" df_modules_install omz-ext:zsh-autosuggestions >/dev/null 2>&1
  assert_contains "$(cat "$TMP/calls")" "git clone --depth=1 https://github.com/zsh-users/zsh-autosuggestions $ZSH_CUSTOM/plugins/zsh-autosuggestions" "clone"
  mkdir -p "$ZSH_CUSTOM/plugins/zsh-autosuggestions"; : > "$TMP/calls"
  PATH="$FB:$SYS" df_modules_install omz-ext:zsh-autosuggestions >/dev/null 2>&1
  assert_eq "" "$(cat "$TMP/calls")" "already present: no clone"
}

test_check_reports_missing() {
  reset_state
  printf 'tool:hyperfine\nomz:git\n' > "$DF_CONFIG/modules.enabled"
  local out rc
  out=$(PATH="$SYS" df_cmd_check 2>&1); rc=$?
  assert_contains "$out" "tool:hyperfine" "missing tool listed"
  assert_not_contains "$out" "omz:git" "omz modules not checked"
  assert_eq 1 "$rc" "non-zero when something is missing"
}

test_select_install_retries_enabled_but_missing() {
  # Enabled on an earlier run that had no package for it (e.g. apt before brew was installed).
  reset_state; fake_env
  printf 'tool:xh\n' > "$DF_CONFIG/modules.enabled"
  df_modules_available > "$DF_CONFIG/modules.known"
  PATH="$FB:$SYS" DOTFILES_ASSUME=defaults df_modules_select_install --all >/dev/null 2>&1
  assert_contains "$(cat "$TMP/calls")" "brew install xh" "already-enabled missing tool installed"
}

test_fix_installs_enabled_but_missing() {
  reset_state; fake_env
  printf 'tool:xh\nomz:git\n' > "$DF_CONFIG/modules.enabled"
  PATH="$FB:$SYS" df_cmd_fix >/dev/null 2>&1
  assert_contains "$(cat "$TMP/calls")" "brew install xh" "fix installs the missing tool"
  : > "$TMP/calls"; mkdir -p "$TMP/has"; printf '#!/bin/sh\n' > "$TMP/has/xh"; chmod +x "$TMP/has/xh"
  PATH="$TMP/has:$FB:$SYS" df_cmd_fix >/dev/null 2>&1
  assert_eq "" "$(cat "$TMP/calls")" "nothing missing: no install"
}

test_check_offers_fix() {
  reset_state; fake_env
  printf 'tool:xh\n' > "$DF_CONFIG/modules.enabled"
  PATH="$FB:$SYS" DOTFILES_ASSUME=no df_cmd_check >/dev/null 2>&1
  assert_eq "" "$(cat "$TMP/calls" 2>/dev/null)" "declined: check installs nothing"
  PATH="$FB:$SYS" DOTFILES_ASSUME=yes df_cmd_check >/dev/null 2>&1
  assert_contains "$(cat "$TMP/calls")" "brew install xh" "accepted: check installs"
  # One by one: yes to the summary, then no to hyperfine and yes to xh.
  : > "$TMP/calls"; printf 'tool:xh\ntool:ast-grep\n' > "$DF_CONFIG/modules.enabled"
  local out
  out=$( df_confirm() { echo "Q: $1" >&2; case "$1" in (*ast-grep*) return 1 ;; esac; return 0; }
    PATH="$FB:$SYS" df_cmd_check 2>&1 )
  assert_contains "$out" "2 module(s) missing" "summary counts missing modules"
  assert_contains "$out" "Q: Install tool:ast-grep?" "asks per module"
  assert_contains "$(cat "$TMP/calls")" "brew install xh" "accepted module installed"
  assert_not_contains "$(cat "$TMP/calls")" "ast-grep" "declined module skipped"
}

test_install_hints_brew_not_loaded() {
  fake_env; rm "$FB/brew"
  mkdir -p "$TMP/linuxbrew"; printf '#!/bin/sh\n' > "$TMP/linuxbrew/brew"; chmod +x "$TMP/linuxbrew/brew"
  local out
  out=$(PATH="$FB:$SYS" DF_BREW_CANDIDATES="$TMP/linuxbrew/brew" df_modules_install tool:xh 2>&1)
  assert_contains "$out" "brew is installed but not loaded" "says brew is not loaded"
  assert_contains "$out" "exec zsh" "tells how to reload"
  assert_not_contains "$out" "no package" "no misleading no-package message"
  out=$(PATH="$FB:$SYS" DF_BREW_CANDIDATES="$TMP/nowhere/brew" df_modules_install tool:xh 2>&1)
  assert_contains "$out" "no package for this system" "no brew at all: unchanged message"
}

test_extract_not_in_manifest() {
  assert_not_contains "$(df_modules_available)" "omz:extract" "extract excluded"
}

# --- Tokens follow modules ---
# pick IDS...: run `modules --all` choosing exactly IDS (y/n fallback, output in $OUT_TK).
pick() {
  OUT_TK=$( PICKED=" $* "
    df_is_tty() { return 0; }; _df_fzf_ok() { return 1; }
    df_confirm() { case "$PICKED" in (*" $(printf '%s' "$1" | sed 's/^Enable \([^ ]*\) .*/\1/') "*) return 0 ;; esac; return 1; }
    _df_var_read() { echo "READ:${1:-hidden}" >> "$TMP/reads"; printf '%s' "${TYPED:-}"; }
    df_modules_select --all 2>&1 )
}
# tk_state ENABLED_IDS...: everything known, the given ids enabled, token file from stdin.
tk_state() {
  reset_state; printf '%s\n' "$@" > "$DF_CONFIG/modules.enabled"; df_modules_available > "$DF_CONFIG/modules.known"
  rm -f "$DF_TOKENS" "$TMP/reads"; ( umask 077; cat > "$DF_TOKENS" )
}

test_tokens_disable_enable_round_trip() {
  local before q="it'\\''s \"\$x\" \\ é"
  tk_state source:mantis omz:git <<EOF
# my comment
export MANTIS_URL='https://mantis.example.com'
export OTHER="\$HOME/x"

export MANTIS_TOKEN='$q'
EOF
  before=$(cat "$DF_TOKENS"; echo .)
  pick omz:git
  assert_contains "$(cat "$DF_TOKENS")" "# dotfiles:off export MANTIS_TOKEN='$q'" "token commented"
  assert_contains "$(cat "$DF_TOKENS")" "# dotfiles:off export MANTIS_URL='https://mantis.example.com'" "url commented"
  assert_contains "$OUT_TK" "MANTIS_TOKEN disabled in" "says so"
  assert_contains "$OUT_TK" "outside the dotfiles" "warns about other scripts"
  assert_not_contains "$OUT_TK" "it's" "value not printed"
  assert_eq "" "$( unset MANTIS_TOKEN; . "$DF_TOKENS"; printf %s "${MANTIS_TOKEN:-}" )" "shell no longer gets it"
  assert_file_mode 600 "$DF_TOKENS"
  pick omz:git source:mantis
  assert_eq "$before" "$(cat "$DF_TOKENS"; echo .)" "round trip gives the file back byte for byte"
  assert_contains "$OUT_TK" "MANTIS_TOKEN re-enabled" "says it is back"
  assert_eq no "$([ -e "$TMP/reads" ] && echo yes || echo no)" "nothing asked"
  assert_file_mode 600 "$DF_TOKENS"
}

test_tokens_untouched_without_transition() {
  local before
  tk_state omz:git <<EOF
export MANTIS_TOKEN='used by another tool'
EOF
  before=$(cat "$DF_TOKENS"); pick omz:git omz:docker
  assert_eq "$before" "$(cat "$DF_TOKENS")" "module off and staying off"
  tk_state source:mantis <<EOF
export MANTIS_TOKEN=''
EOF
  before=$(cat "$DF_TOKENS"); pick source:mantis omz:git
  assert_eq "$before" "$(cat "$DF_TOKENS")" "module on and staying on: empty key not asked again"
  assert_eq no "$([ -e "$TMP/reads" ] && echo yes || echo no)" "nothing asked"
}

test_tokens_enable_asks_for_missing_and_empty() {
  tk_state omz:git <<EOF
export MANTIS_TOKEN=''
EOF
  TYPED="ty'ped" pick omz:git source:mantis
  assert_eq "READ:public READ:hidden" "$(tr '\n' ' ' < "$TMP/reads" | sed 's/ $//')" "url typed visibly, token hidden"
  assert_eq "ty'ped|ty'ped" "$( . "$DF_TOKENS"; printf '%s|%s' "$MANTIS_URL" "$MANTIS_TOKEN" )" "typed values saved"
  assert_not_contains "$OUT_TK" "ty'ped" "value not printed"
  tk_state omz:git <<EOF
export MANTIS_TOKEN='kept'
EOF
  TYPED='' pick omz:git source:mantis
  assert_contains "$(cat "$DF_TOKENS")" "export MANTIS_URL=''" "Enter writes the key empty"
  assert_contains "$OUT_TK" "dotfiles var update MANTIS_URL" "with the hint"
  assert_contains "$(cat "$DF_TOKENS")" "export MANTIS_TOKEN='kept'" "set key untouched"
}

test_tokens_enable_prompts_in_a_terminal() {
  command -v python3 >/dev/null 2>&1 || { echo "SKIP: test_tokens_enable_prompts_in_a_terminal (python3 missing)"; return 0; }
  local out
  tk_state omz:git </dev/null
  out=$(ROOT=$ROOT pty_run '. "$ROOT/lib/common.sh"; . "$ROOT/lib/modules.sh"; . "$ROOT/lib/tokens.sh"
    _df_fzf_ok() { return 1; }; df_confirm() { case "$1" in *source:mantis*) return 0 ;; esac; return 1; }
    df_modules_select --all' 'Value:' 'https://mantis.example.com\r' 'Value:' 'hidden-tok\r')
  assert_eq "https://mantis.example.com|hidden-tok" "$( . "$DF_TOKENS"; printf '%s|%s' "$MANTIS_URL" "$MANTIS_TOKEN" )" "both values typed and saved"
  assert_contains "$out" "https://mantis.example.com" "public value echoed"
  assert_not_contains "$out" "hidden-tok" "token not echoed"
}

test_tokens_enable_without_terminal() {
  local out
  tk_state omz:git </dev/null; rm -f "$DF_TOKENS"
  out=$( _df_var_read() { echo read >> "$TMP/reads"; }; DOTFILES_ASSUME=yes df_modules_select --all 2>&1 </dev/null )
  assert_eq no "$([ -e "$TMP/reads" ] && echo yes || echo no)" "never reads"
  assert_contains "$(cat "$DF_TOKENS")" "export MANTIS_URL=''
export MANTIS_TOKEN=''" "keys written empty"
  assert_contains "$out" "dotfiles var update MANTIS_TOKEN" "hint"
  assert_file_mode 600 "$DF_TOKENS"
  # --new is a transition too
  tk_state omz:git </dev/null; grep -vxF source:mantis "$DF_CONFIG/modules.known" > "$TMP/k"; cp "$TMP/k" "$DF_CONFIG/modules.known"
  DOTFILES_ASSUME=yes df_modules_select --new >/dev/null 2>&1 </dev/null
  assert_contains "$(cat "$DF_TOKENS")" "export MANTIS_TOKEN=''" "--new writes the keys too"
}

test_tokens_shared_key_stays() {
  local d="$TMP/shared"
  mkdir -p "$d"; cp "$ROOT/modules.conf" "$d/"
  printf '# dotfiles:public\n# dotfiles:modules source:mantis,omz:docker\nexport SHARED=\n# dotfiles:modules source:mantis\nexport OWN=\n' > "$d/tokens.example"
  tk_state source:mantis omz:docker <<EOF
export SHARED='s'
export OWN=''
EOF
  DF_DIR=$d pick omz:docker
  assert_eq "export SHARED='s'
# dotfiles:off export OWN=''" "$(cat "$DF_TOKENS")" "key needed by another enabled module kept, empty key commented"
  DF_DIR=$d pick
  assert_contains "$(cat "$DF_TOKENS")" "# dotfiles:off export SHARED='s'" "commented once no module needs it"
}

test_tokens_multiline_value_left_active() {
  local before
  tk_state source:mantis <<'EOF'
export MANTIS_TOKEN='line one
line two'
export MANTIS_URL=foo\
bar
EOF
  before=$(cat "$DF_TOKENS"); pick omz:git
  assert_eq "$before" "$(cat "$DF_TOKENS")" "multi-line values untouched"
  assert_contains "$OUT_TK" "MANTIS_TOKEN spans several lines" "warns (quotes)"
  assert_contains "$OUT_TK" "MANTIS_URL spans several lines" "warns (backslash)"
}

test_tokens_toggle_failed_write() {
  local before
  tk_state source:mantis <<EOF
$(printf '# %s\n' $(seq 1 900))
export MANTIS_TOKEN='secret-1'
EOF
  before=$(cat "$DF_TOKENS")
  OUT_TK=$( ulimit -f 1; pick omz:git; printf '%s' "$OUT_TK" )
  assert_eq "$before" "$(cat "$DF_TOKENS")" "disable on a full disk: file unchanged"
  assert_contains "$OUT_TK" "left as it was" "says so"; assert_not_contains "$OUT_TK" "MANTIS_TOKEN disabled" "no success line"
  pick omz:git; before=$(cat "$DF_TOKENS")
  OUT_TK=$( ulimit -f 1; pick omz:git source:mantis; printf '%s' "$OUT_TK" )
  assert_eq "$before" "$(cat "$DF_TOKENS")" "enable on a full disk: file unchanged"
  assert_not_contains "$OUT_TK" "re-enabled" "no success line"; assert_not_contains "$OUT_TK" "secret-1" "value not printed"
  assert_eq ".dotfiles-tokens" "$(cd "$HOME" && ls -d .dotfiles-tokens*)" "no temporary file left"
}

test_tokens_value_set_another_way() {
  tk_state omz:git <<EOF
MANTIS_TOKEN=other; export MANTIS_TOKEN
EOF
  TYPED='' pick omz:git source:mantis
  assert_not_contains "$(cat "$DF_TOKENS")" "export MANTIS_TOKEN=" "enable: no empty line that would hide the value"
  assert_contains "$OUT_TK" "MANTIS_TOKEN already has a value" "enable: warns"
  tk_state source:mantis <<EOF
export MANTIS_TOKEN='a'
[ -n "\${MANTIS_TOKEN:-}" ] || export MANTIS_TOKEN='b'
EOF
  pick omz:git
  assert_contains "$OUT_TK" "MANTIS_TOKEN still has a value" "disable: warns that it is still active"
  assert_not_contains "$OUT_TK" "MANTIS_TOKEN disabled" "disable: does not claim the opposite"
}

test_tokens_disable_leaves_blocks_alone() {
  local before
  tk_state source:mantis <<'EOF'
if [ -d / ]; then
  export MANTIS_TOKEN='first-1'
else
  export MANTIS_TOKEN='second-1'
fi
export HF_TOKEN='after'
EOF
  before=$(cat "$DF_TOKENS"); pick omz:git
  assert_eq "$before" "$(cat "$DF_TOKENS")" "if/else block: file identical"
  assert_contains "$OUT_TK" "MANTIS_TOKEN still has a value" "warns that it is still active"
  assert_eq after "$( . "$DF_TOKENS"; printf %s "$HF_TOKEN" )" "the next token still loads"
}

# --- source:mantis-release renamed source:mantis ---
test_renamed_module_stays_enabled() {
  local out before
  reset_state; rm -f "$DF_TOKENS"
  printf 'omz:git\nsource:mantis-release\n' > "$DF_CONFIG/modules.enabled"
  df_modules_available | sed 's/^source:mantis$/source:mantis-release/' > "$DF_CONFIG/modules.known"
  assert_eq "omz:git source:mantis" "$(df_modules_enabled | tr '\n' ' ' | sed 's/ $//')" "old id read as the new one"
  assert_eq "" "$(df_modules_new)" "not offered as a new module"
  # Known under the old id and switched off: never proposed again, even in a catalog where it is on by default.
  mkdir -p "$TMP/on"; sed 's/^\(source:mantis|.*|\)off|/\1on|/' "$ROOT/modules.conf" > "$TMP/on/modules.conf"
  sed '/mantis/d' "$DF_CONFIG/modules.enabled" > "$TMP/on/e"; cp "$DF_CONFIG/modules.enabled" "$TMP/on/keep"; cp "$TMP/on/e" "$DF_CONFIG/modules.enabled"
  assert_eq on "$(DF_DIR="$TMP/on" df_module_field source:mantis default)" "catalog of this check"
  ( DF_DIR="$TMP/on"; _df_prechecked source:mantis ) && _t_fail "old id in modules.known not read by the preselection" || _t_pass
  cp "$TMP/on/keep" "$DF_CONFIG/modules.enabled"
  before=$(cat "$DF_CONFIG/modules.enabled"); DOTFILES_ASSUME=yes "$ROOT/bin/dotfiles" _first-prompt >/dev/null 2>&1
  assert_eq "$before" "$(cat "$DF_CONFIG/modules.enabled")" "first prompt leaves the file alone"
  pick omz:git source:mantis
  assert_eq "omz:git source:mantis" "$(tr '\n' ' ' < "$DF_CONFIG/modules.enabled" | sed 's/ $//')" "saved once, under the new id"
  assert_eq 1 "$(grep -c mantis "$DF_CONFIG/modules.known")" "known once too"
  assert_eq no "$([ -e "$DF_TOKENS" ] && echo yes || echo no)" "rename is not a transition"
  printf 'source:mantis-release\n' > "$DF_CONFIG/modules.enabled"; pick omz:git
  assert_eq "omz:git" "$(cat "$DF_CONFIG/modules.enabled")" "can be disabled"
  assert_contains "$(DOTFILES_UNAME=Linux df_cmd__legacy_ids)" "source:mantis" "still in the pre-manifest set"
}

run_tests
