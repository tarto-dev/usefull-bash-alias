# Modules catalogue: manifest, selection, installation. Sourced after common.sh/installers.sh; bash 3.2 compatible.

# Single source of truth for the modules a pre-manifest install had enabled (see df_cmd__legacy_ids).
DF_LEGACY_MODULES="omz:git omz:urltools omz:bgnotify omz-ext:zsh-autosuggestions omz-ext:zsh-syntax-highlighting
source:aliases-system source:aliases-git source:aliases-macos source:aliases-linux
source:functions-git source:functions-files source:functions-network source:functions-utils
tool:fzf tool:zoxide tool:thefuck tool:lando script:eza script:bat script:welcome script:p10k
omz-ext:zsh-history-enquirer source:lc-release source:smart-commit source:mantis"

# Manifest lines (comments and blanks stripped).
_df_manifest() { grep -v '^[[:space:]]*\(#\|$\)' "$DF_DIR/modules.conf" 2>/dev/null; }

df_modules_available() {
  local os id type target def mos desc
  os=$(df_os)
  _df_manifest | while IFS='|' read -r id type target def mos desc; do
    case ",$mos," in *,all,*|*",$os,"*) printf '%s\n' "$id" ;; esac
  done
}

# df_module_field ID FIELD (type|target|default|os|description)
df_module_field() {
  local want=$1 field=$2 id type target def mos desc
  _df_manifest | while IFS='|' read -r id type target def mos desc; do
    [ "$id" = "$want" ] || continue
    case "$field" in
      type) printf '%s\n' "$type" ;; target) printf '%s\n' "$target" ;; default) printf '%s\n' "$def" ;;
      os) printf '%s\n' "$mos" ;; description) printf '%s\n' "$(df_tr "$desc")" ;;
    esac
    break
  done
}

# _df_ids FILE: the ids listed in FILE, a renamed module under its current id (same mapping in zsh/loader.zsh).
_df_ids() { sed 's/^source:mantis-release$/source:mantis/' "$1" 2>/dev/null | awk '!seen[$0]++'; }

df_modules_enabled() { _df_ids "$DF_CONFIG/modules.enabled"; }

# One grep instead of one per id: this runs before the first prompt of every shell.
df_modules_new() {
  df_modules_available | grep -vxF -f <(_df_ids "$DF_CONFIG/modules.known")
  return 0
}

# _df_list_add FILE ID / _df_list_remove FILE ID: one id per line, idempotent.
_df_list_add() {
  mkdir -p "$(dirname "$1")"
  grep -qxF -- "$2" "$1" 2>/dev/null || { df_ensure_eol "$1"; printf '%s\n' "$2" >> "$1"; }
}
_df_list_remove() {
  [ -f "$1" ] || return 0
  grep -vxF -- "$2" "$1" > "$1.tmp"; mv "$1.tmp" "$1"
}

# fzf >= 0.45 needed: load event (0.36) and transform action (0.45).
_df_fzf_ok() {
  local v
  command -v fzf >/dev/null 2>&1 || return 1
  v=$(fzf --version 2>/dev/null | awk '{print $1}')
  case "$v" in [0-9]*.[0-9]*.[0-9]*) ;; *) return 1 ;; esac
  ! df_semver_gt 0.45.0 "$v"
}

# _df_fzf_select N_ON: stdin = "id<TAB>description" lines, the first N_ON preselected.
# Enter with nothing selected prints __NONE__ (exit 0); Esc/Ctrl-C exit non-zero = cancel.
# DF_FZF_EXTRA is appended to the load binding (tests only).
_df_fzf_select() {
  local binds=first i=0
  while [ "$i" -lt "$1" ]; do binds="$binds+toggle+down"; i=$((i + 1)); done
  fzf --multi --layout=reverse --delimiter='\t' --with-nth=1,2 \
    --bind "load:$binds+first${DF_FZF_EXTRA:-}" \
    --bind 'enter:transform:[ "$FZF_SELECT_COUNT" -eq 0 ] && echo "become(echo __NONE__)" || echo accept' \
    --header "$(df_tr 'Tab: tick/untick, Enter: confirm')"
}

# _df_prechecked ID: the proposed answer for ID. Once a selection is saved, the current choice;
# the manifest default only for ids never enabled and not yet known (fresh install, new modules).
_df_prechecked() {
  if [ -f "$DF_CONFIG/modules.enabled" ]; then
    df_modules_enabled | grep -qxF -- "$1" && return 0
    _df_ids "$DF_CONFIG/modules.known" | grep -qxF -- "$1" && return 1
  fi
  [ "$(df_module_field "$1" default)" = on ]
}

# df_modules_select --all|--new: ask which modules to enable, update enabled/known.
# DOTFILES_ASSUME=defaults takes the proposed answers (what Enter gives). Returns 1 on cancel and
# when there is nobody to ask (no TTY, no DOTFILES_ASSUME): nothing is changed then.
df_modules_select() {
  local mode=${1:---new} ids id chosen='' def desc on ordered n_on out rc f before after
  case "$mode" in --all) ids=$(df_modules_available) ;; --new) ids=$(df_modules_new) ;; *) df_err "Unknown option: %s (--all or --new)" "$mode"; return 2 ;; esac
  [ -n "$ids" ] || return 0
  if [ -z "${DOTFILES_ASSUME:-}" ] && ! df_is_tty; then
    df_warn "No terminal: modules unchanged (DOTFILES_ASSUME=defaults accepts the preselection)."
    return 1
  fi
  on=$(for id in $ids; do _df_prechecked "$id" && echo "$id"; done)
  # pre-checked first, so fzf can select them as a block
  ordered=$(printf '%s\n' "$on"; for id in $ids; do printf '%s\n' "$on" | grep -qxF -- "$id" || echo "$id"; done)
  n_on=$(printf '%s\n' "$on" | grep -c .)

  if [ "${DOTFILES_ASSUME:-}" = defaults ]; then
    chosen=$on
  elif [ -z "${DOTFILES_ASSUME:-}" ] && _df_fzf_ok && df_is_tty; then
    out=$(for id in $ordered; do printf '%s\t%s\n' "$id" "$(df_module_field "$id" description)"; done \
      | _df_fzf_select "$n_on"); rc=$?
    if [ "$rc" -ne 0 ]; then df_warn "Selection cancelled"; return 1; fi
    [ "$out" = __NONE__ ] && out=''
    chosen=$(printf '%s\n' "$out" | cut -f1)
  else
    for id in $ordered; do
      def=n; printf '%s\n' "$on" | grep -qxF -- "$id" && def=y
      desc=$(df_module_field "$id" description)
      if df_confirm "$(df_t "Enable %s (%s)?" "$id" "$desc")" "$def"; then chosen="$chosen$id
"; fi
    done
  fi

  mkdir -p "$DF_CONFIG"
  before=$(df_modules_enabled)
  for f in "$DF_CONFIG/modules.enabled" "$DF_CONFIG/modules.known"; do
    [ ! -f "$f" ] || { _df_ids "$f" > "$f.tmp" && mv "$f.tmp" "$f"; } # save renamed ids under their current name
  done
  for id in $ids; do
    if printf '%s\n' "$chosen" | grep -qxF -- "$id"; then _df_list_add "$DF_CONFIG/modules.enabled" "$id"
    elif [ "$mode" = --all ]; then _df_list_remove "$DF_CONFIG/modules.enabled" "$id"; fi
    _df_list_add "$DF_CONFIG/modules.known" "$id"
  done
  [ -f "$DF_CONFIG/modules.enabled" ] || : > "$DF_CONFIG/modules.enabled"
  after=$(df_modules_enabled)
  # Subshell: a token file that cannot be written is reported, the module installs still run.
  ( df_tokens_follow "$(printf '%s\n' "$before" | grep -vxF -f <(printf '%s\n' "$after"))" \
    "$(printf '%s\n' "$after" | grep -vxF -f <(printf '%s\n' "$before"))" )
  return 0
}

df_cmd__legacy_ids() {
  local avail id
  avail=$(df_modules_available)
  for id in $DF_LEGACY_MODULES; do printf '%s\n' "$avail" | grep -xF -- "$id"; done
}

# First run after the upgrade: keep exactly what the pre-manifest install loaded, no prompt.
df_modules_migrate() {
  [ -f "$DF_CONFIG/modules.enabled" ] && return 0
  mkdir -p "$DF_CONFIG"
  df_cmd__legacy_ids > "$DF_CONFIG/modules.enabled"
  cp "$DF_CONFIG/modules.enabled" "$DF_CONFIG/modules.known"
}

# _df_target_key TARGET KEY: value of key=value in a tool target (values contain no spaces).
_df_target_key() {
  local w
  for w in $1; do case "$w" in "$2="*) printf '%s\n' "${w#*=}"; return 0 ;; esac; done
  return 1
}

_df_install_tool() { # ID: 0 ok/skipped, 1 failed
  local id=$1 name=${1#*:} target mgr pkg hint b
  command -v "$name" >/dev/null 2>&1 && return 0
  target=$(df_module_field "$id" target)
  mgr=$(df_pkg_manager)
  hint=$(_df_target_key "$target" hint)
  if [ "$mgr" != none ] && pkg=$(_df_target_key "$target" "$mgr"); then
    df_info "Installing %s..." "$name"
    df_pkg_install $pkg
    return $?
  fi
  # Installed but not in PATH (shell opened before brew shellenv was added): say so, not "no package".
  if [ "$mgr" != brew ] && _df_target_key "$target" brew >/dev/null; then
    for b in ${DF_BREW_CANDIDATES:-/home/linuxbrew/.linuxbrew/bin/brew $HOME/.linuxbrew/bin/brew /opt/homebrew/bin/brew /usr/local/bin/brew}; do
      [ -x "$b" ] || continue
      df_warn "%s: brew is installed but not loaded in this shell (%s). Run \"exec zsh\" and try again (or add eval \"\$(%s shellenv)\" to ~/.zshrc.local)." "$name" "$b" "$b"
      return 0
    done
  fi
  if [ -n "$hint" ]; then df_warn "%s: no package for this system, install it by hand: %s" "$name" "$hint"
  else df_warn "%s: no package for this system" "$name"; fi
  return 0
}

_df_install_omz_ext() { # ID
  local name=${1#*:} dest url
  dest="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/plugins/$name"
  [ -d "$dest" ] && return 0
  url=$(df_module_field "$1" target)
  df_info "Installing plugin %s..." "$name"
  git clone --depth=1 "$url" "$dest"
}

# df_modules_install IDS...: never aborts on one failure; returns the failure count.
df_modules_install() {
  local id type fails=0 fn
  for id in "$@"; do
    type=$(df_module_field "$id" type)
    case "$type" in
      tool) _df_install_tool "$id" ;;
      omz-ext) _df_install_omz_ext "$id" ;;
      script) fn=$(df_module_field "$id" target); "$fn" ;;
      *) continue ;;
    esac || { df_warn "Installing %s failed, the other modules go on" "$id"; fails=$((fails + 1)); }
  done
  return $fails
}

# df_modules_select_install --all|--new: select, then install every enabled module still missing,
# not only the newly enabled ones: a tool skipped on an earlier run (no package then) gets another
# try. Returns select's status on cancel, else the install failure count.
df_modules_select_install() {
  local todo
  df_modules_select "$1" || return $?
  todo=$(df_modules_missing)
  # shellcheck disable=SC2086
  [ -z "$todo" ] || df_modules_install $todo
}

df_cmd_modules() { df_modules_select_install --all; }

_df_module_installed() { # ID
  local name=${1#*:}
  case "$1" in
    script:bat) command -v bat >/dev/null 2>&1 || command -v batcat >/dev/null 2>&1 ;;
    script:welcome) command -v fortune >/dev/null 2>&1 && command -v ponysay >/dev/null 2>&1 && command -v lolcat >/dev/null 2>&1 ;;
    script:p10k) [ -d "${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/themes/powerlevel10k" ] ;;
    omz-ext:*) [ -d "${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/plugins/$name" ] ;;
    *) command -v "$name" >/dev/null 2>&1 ;;
  esac
}

# df_modules_missing: enabled modules that install something (tool, script, omz-ext) and are not
# installed yet, one per line.
df_modules_missing() {
  local id
  for id in $(df_modules_enabled); do
    case "$(df_module_field "$id" type)" in tool|script|omz-ext) _df_module_installed "$id" || echo "$id" ;; esac
  done
}

df_cmd_check() {
  local id hint missing n
  missing=$(df_modules_missing)
  for id in $(df_modules_enabled); do
    case "$(df_module_field "$id" type)" in tool|script|omz-ext) ;; *) continue ;; esac
    if ! printf '%s\n' "$missing" | grep -qxF -- "$id"; then df_ok "%s installed" "$id"
    else
      hint=$(_df_target_key "$(df_module_field "$id" target)" hint)
      if [ -n "$hint" ]; then df_warn "%s missing (install by hand: %s)" "$id" "$hint"; else df_warn "%s missing" "$id"; fi
    fi
  done
  [ -z "$missing" ] && return 0
  n=$(printf '%s\n' "$missing" | wc -l | tr -d ' ')
  df_confirm "$(df_t "%s module(s) missing: install them one by one?" "$n")" y || return 1
  for id in $missing; do df_confirm "$(df_t "Install %s?" "$id")" y && df_modules_install "$id"; done
  [ -z "$(df_modules_missing)" ]
}

df_cmd_doctor() { df_cmd_check "$@"; }

# df_cmd_fix: install every enabled module still missing, without asking.
df_cmd_fix() {
  local todo
  todo=$(df_modules_missing)
  [ -n "$todo" ] || { df_ok "Nothing to fix: every enabled module is installed."; return 0; }
  # shellcheck disable=SC2086
  df_modules_install $todo
}
