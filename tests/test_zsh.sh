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

test_loader_reads_renamed_module() {
  local want; want="sources=ext/mantis.zsh"
  assert_contains "$(plan source:mantis-release)
" "$want
" "old id loads the renamed module"
  assert_contains "$(plan source:mantis-release source:mantis)
" "$want
" "both ids: loaded once"
  printf '%s\n' source:mantis-release > "$CFG/modules.enabled"
  local out; out=$(zsh -c 'source ~/.zshrc; alias' </dev/null 2>&1)
  for a in mantis mantis-changes mantis-list mantis-status mantis-assign mantis-note mantis-open mantis-release release-notes; do
    assert_contains "
$out" "
$a=" "alias $a"
  done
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
  printf '#!/bin/sh\necho WELCOME-BANNER\n' > "$bin/fortune"; printf '#!/bin/sh\ncat\n' > "$bin/ponysay"
  chmod +x "$bin/fortune" "$bin/ponysay"
  printf '%s\n' omz:git tool:fzf tool:atuin script:welcome > "$CFG/modules.enabled"
  out=$(PATH="$bin:$PATH" zsh -i -c 'echo ok' </dev/null 2>&1)
  assert_eq ok "$out" "no zle noise nor banner in zsh -i -c"
}

# Fake repo: real zsh files, a bin/dotfiles that only logs (and can enable a module).
FD="$TMP/fakedf"
mkdir -p "$FD/bin"
for f in zsh ext aliases functions modules.conf; do ln -s "$ROOT/$f" "$FD/$f"; done
cat > "$FD/bin/dotfiles" <<'EOF'
#!/bin/sh
case "$1" in
  _tr) printf '%s\n' "$2" ;;
  uninstall)
    # Changes the state the wrapper watches for a reload; uninstall must still not reload.
    echo omz:docker >> "$XDG_CONFIG_HOME/dotfiles/modules.enabled" ;;
  _first-prompt|modules)
    t=no; [ -t 0 ] && [ -t 1 ] && t=yes
    echo "$1 tty=$t" >> "$FAKE_LOG"
    [ -z "${FAKE_DISABLE:-}" ] || echo "# dotfiles:off export $FAKE_DISABLE='x'" >> "$HOME/.dotfiles-tokens"
    [ -z "${FAKE_ADD_MODULE:-}" ] || echo omz:docker >> "$XDG_CONFIG_HOME/dotfiles/modules.enabled" ;;
esac
[ "$1" = modules ] && exit "${FAKE_MODULES_RC:-0}"
exit 0
EOF
chmod +x "$FD/bin/dotfiles"
export FAKE_LOG="$TMP/fake.log" TMP

# ZDOTDIR whose .zshrc optionally fakes p10k instant prompt (fds parked in __p9k_fd_N, restored by
# a sched +0 queued from the first precmd, as p10k does), then sources the real ~/.zshrc.
ZD="$TMP/zd"; mkdir -p "$ZD"
cat > "$ZD/.zshrc" <<'EOF'
[[ -n $SIM_NOZLE ]] && unsetopt zle
if [[ -n $SIM_P10K ]]; then
  exec {__p9k_fd_0}<&0 {__p9k_fd_1}>&1 {__p9k_fd_2}>&2 0</dev/null 1>$TMP/ip.out 2>&1
  typeset -gi __p9k_instant_prompt_active=1
  _sim_cleanup() {
    unset __p9k_instant_prompt_active
    exec 0<&$__p9k_fd_0 1>&$__p9k_fd_1 2>&$__p9k_fd_2 {__p9k_fd_0}>&- {__p9k_fd_1}>&- {__p9k_fd_2}>&-
    unset __p9k_fd_0 __p9k_fd_1 __p9k_fd_2
    command cat $TMP/ip.out
  }
  _sim_precmd_first() { zmodload zsh/sched; sched +0 _sim_cleanup; precmd_functions=(${precmd_functions:#_sim_precmd_first}); }
  precmd_functions=(_sim_precmd_first)
fi
source $HOME/.zshrc
print -r -- "fzf=${DF_FZF_LOADED:-} atuin=${DF_ATUIN_LOADED:-}" > $TMP/loaded
PS1='DFPROMPT> '
EOF

# zsh_pty: interactive zsh (ZDOTDIR=$ZD) in a pty; wait for the prompt, let hooks run, exit.
# Transcript in $TMP/pty.out.
zsh_pty() {
  ZDOTDIR="$ZD" TMP="$TMP" python3 - <<'PY'
import os, pty, time, select
pid, fd = pty.fork()
if pid == 0:
    os.execvp('zsh', ['zsh', '-i'])
out = b''
def pump(until, timeout):
    global out
    end = time.time() + timeout
    while time.time() < end and until not in out:
        r, _, _ = select.select([fd], [], [], 0.1)
        if r:
            try:
                d = os.read(fd, 4096)
            except OSError:
                return
            if not d: return
            out += d
pump(b'DFPROMPT>', 10)
pump(b'\0never', 1)
try:
    os.write(fd, b'exit\r')
except OSError:
    pass
end = time.time() + 5
while time.time() < end and os.waitpid(pid, os.WNOHANG) == (0, 0):
    pump(b'\0never', 0.2)
open(os.environ['TMP'] + '/pty.out', 'wb').write(out)
PY
}

pty_setup() { # fake fzf/atuin/fortune/ponysay on PATH, all four modules on
  local bin="$TMP/ptybin"
  rm -rf "$bin"; mkdir -p "$bin"
  printf '#!/bin/sh\necho "typeset -g DF_FZF_LOADED=1"\n' > "$bin/fzf"
  printf '#!/bin/sh\necho "typeset -g DF_ATUIN_LOADED=1"\n' > "$bin/atuin"
  printf '#!/bin/sh\necho WELCOME-BANNER\n' > "$bin/fortune"; printf '#!/bin/sh\ncat\n' > "$bin/ponysay"
  chmod +x "$bin"/*
  printf '%s\n' omz:git tool:fzf tool:atuin script:welcome > "$CFG/modules.enabled"
  : > "$FAKE_LOG"; rm -f "$TMP/loaded" "$TMP/pty.out"
  PTY_PATH="$bin:$PATH"
}

test_instant_prompt_loads_tools_and_runs_first_prompt() {
  command -v python3 >/dev/null 2>&1 || { echo "SKIP: test_instant_prompt_loads_tools_and_runs_first_prompt (python3 missing)"; return 0; }
  local sim
  for sim in '' 1; do
    pty_setup
    SIM_P10K=$sim DOTFILES_DIR="$FD" PATH="$PTY_PATH" zsh_pty
    assert_eq "fzf=1 atuin=1" "$(cat "$TMP/loaded" 2>/dev/null)" "fzf and atuin loaded (instant prompt: ${sim:-no})"
    assert_eq "_first-prompt tty=yes" "$(cat "$FAKE_LOG")" "_first-prompt run once on the tty (instant prompt: ${sim:-no})"
    assert_contains "$(cat "$TMP/pty.out")" "WELCOME-BANNER" "welcome shown (instant prompt: ${sim:-no})"
    assert_not_contains "$(cat "$TMP/pty.out")" "new terminal" "no reload hint when modules unchanged"
  done
}

test_first_prompt_hints_new_terminal_when_modules_change() {
  command -v python3 >/dev/null 2>&1 || { echo "SKIP: test_first_prompt_hints_new_terminal_when_modules_change (python3 missing)"; return 0; }
  pty_setup
  FAKE_ADD_MODULE=1 SIM_P10K=1 DOTFILES_DIR="$FD" PATH="$PTY_PATH" zsh_pty
  assert_contains "$(cat "$TMP/pty.out")" "Open a new terminal to load the new modules." "reload hint"
}

test_first_prompt_hook_silent_without_tty() {
  pty_setup
  local out; out=$(SIM_P10K=1 DOTFILES_DIR="$FD" PATH="$PTY_PATH" ZDOTDIR="$ZD" zsh -i -c 'echo ok' </dev/null 2>&1)
  assert_eq "" "$(cat "$FAKE_LOG")" "no _first-prompt without a tty"
  assert_eq "fzf= atuin=" "$(cat "$TMP/loaded")" "no zle tools without a tty"
}

test_wrapper_reloads_after_modules_change() {
  printf '%s\n' omz:git > "$CFG/modules.enabled"
  local out
  out=$(DOTFILES_DIR="$FD" ZDOTDIR="$ZD" zsh -i -c 'dotfiles modules; echo after' </dev/null 2>&1)
  assert_contains "$out" "after" "no reload when modules.enabled is unchanged"
  out=$(FAKE_ADD_MODULE=1 DOTFILES_DIR="$FD" ZDOTDIR="$ZD" zsh -i -c 'dotfiles modules; echo after' </dev/null 2>&1)
  assert_not_contains "$out" "after" "exec zsh when modules.enabled changed"
}

test_wrapper_drops_disabled_tokens_on_reload() {
  printf '%s\n' omz:git > "$CFG/modules.enabled"
  printf "# dotfiles:off export OLD_OFF='x'\n" > "$HOME/.dotfiles-tokens"
  echo 'print -r -- "tok=${MANTIS_TOKEN:-none} old=${OLD_OFF:-none}" > $TMP/tok' > "$ZD/.zshenv" # read by the reloaded shell too
  OLD_OFF=set-elsewhere MANTIS_TOKEN=old FAKE_DISABLE=MANTIS_TOKEN FAKE_ADD_MODULE=1 DOTFILES_DIR="$FD" ZDOTDIR="$ZD" zsh -i -c 'dotfiles modules; echo after' </dev/null >/dev/null 2>&1
  assert_eq "tok=none old=set-elsewhere" "$(cat "$TMP/tok")" "the reloaded shell loses the key just disabled, not those disabled before"
  rm -f "$ZD/.zshenv" "$HOME/.dotfiles-tokens"
}

test_wrapper_reloads_even_when_modules_installs_fail() {
  printf '%s\n' omz:git > "$CFG/modules.enabled"
  local out
  out=$(FAKE_MODULES_RC=1 FAKE_ADD_MODULE=1 DOTFILES_DIR="$FD" ZDOTDIR="$ZD" zsh -i -c 'dotfiles modules; echo after' </dev/null 2>&1)
  assert_not_contains "$out" "after" "exec zsh when modules.enabled changed despite a failed install"
  out=$(FAKE_MODULES_RC=1 DOTFILES_DIR="$FD" ZDOTDIR="$ZD" zsh -i -c 'dotfiles modules; echo "rc=$?"' </dev/null 2>&1)
  assert_contains "$out" "rc=1" "failed install status is still returned"
}

test_wrapper_does_not_reload_after_uninstall() {
  printf '%s\n' omz:git > "$CFG/modules.enabled"
  local out
  out=$(DOTFILES_DIR="$FD" ZDOTDIR="$ZD" zsh -i -c 'dotfiles uninstall; echo "after rc=$?"' </dev/null 2>&1)
  assert_contains "$out" "after rc=0" "no exec zsh after uninstall, even when modules.enabled changed"
}

test_first_prompt_runs_once_without_zle() {
  command -v python3 >/dev/null 2>&1 || { echo "SKIP: test_first_prompt_runs_once_without_zle (python3 missing)"; return 0; }
  pty_setup
  SIM_NOZLE=1 DOTFILES_DIR="$FD" PATH="$PTY_PATH" zsh_pty
  assert_eq "_first-prompt tty=yes" "$(cat "$FAKE_LOG")" "_first-prompt run once on the tty without zle"
  pty_setup
  FAKE_ADD_MODULE=1 SIM_NOZLE=1 DOTFILES_DIR="$FD" PATH="$PTY_PATH" zsh_pty
  assert_contains "$(cat "$TMP/pty.out")" "Open a new terminal to load the new modules." "reload hint without zle"
  pty_setup
  SIM_P10K=1 SIM_NOZLE=1 DOTFILES_DIR="$FD" PATH="$PTY_PATH" zsh_pty
  assert_eq "_first-prompt tty=yes" "$(cat "$FAKE_LOG")" "_first-prompt gets the real tty under p10k without zle"
  local out; out=$(SIM_NOZLE=1 DOTFILES_DIR="$FD" PATH="$PTY_PATH" ZDOTDIR="$ZD" zsh -i -c 'echo ok' </dev/null 2>&1)
  assert_eq ok "$out" "zsh -i -c stays silent without zle"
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

test_smart_commit_mantis_link() {
  local bin="$TMP/scbin" run='source $DOTFILES_DIR/ext/smart-commit.zsh; smart-commit'
  mkdir -p "$bin"; printf '#!/bin/sh\nprintf "%%s\\n" "$@"\n' > "$bin/claude"; chmod +x "$bin/claude"
  git init -q "$TMP/sc"; git -C "$TMP/sc" checkout -q -b fix/12345-x
  local out; out=$(cd "$TMP/sc" && PATH="$bin:$PATH" MANTIS_URL=https://mantis.example.com/ zsh -c "$run" 2>&1)
  assert_contains "$out" "Refs: [#NNNNN](https://mantis.example.com/view.php?id=NNNNN)
- Provide summary" "link built from MANTIS_URL"
  out=$(cd "$TMP/sc" && unset MANTIS_URL && PATH="$bin:$PATH" zsh -c "$run" 2>&1)
  assert_not_contains "$out" "view.php" "no link without MANTIS_URL"; assert_contains "$out" "one by one
- Provide summary" "the line is gone"
}

run_tests
