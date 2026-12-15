# _df_off_keys: the token keys disabled with their module, one per line.
_df_off_keys() { sed -n 's/^# dotfiles:off [[:blank:]]*export \([A-Z0-9_]*\)=.*/\1/p' "$DF_TOKENS" 2>/dev/null; }

# dotfiles wrapper: runs the CLI, then applies what only the current shell can do.
dotfiles() {
  local before after rc enabled
  local -a off off_before
  before=$(git -C "$DF_DIR" rev-parse HEAD 2>/dev/null)
  [[ $1 == modules ]] && enabled=$(cat "$DF_CONFIG/modules.enabled" 2>/dev/null) off_before=(${(f)"$(_df_off_keys)"})
  "$DF_DIR/bin/dotfiles" "$@"; rc=$?
  [[ $1 == modules ]] || (( rc == 0 )) || return $rc
  case $1 in
    update|rollback)
      after=$(git -C "$DF_DIR" rev-parse HEAD 2>/dev/null)
      [[ -n $before && $before != $after && -o interactive ]] && exec zsh ;;
    modules)
      if [[ $enabled != "$(cat "$DF_CONFIG/modules.enabled" 2>/dev/null)" && -o interactive ]]; then
        # exec keeps the environment: drop the tokens this change disabled.
        off=(${(f)"$(_df_off_keys)"}); off=(${off:|off_before})
        (( $#off )) && unset $off
        exec zsh
      fi ;;
    uninstall) ;;  # never reload: the repo this shell would source may be gone
    var)
      case $2 in
        add|update) [[ -f $DF_TOKENS ]] && source "$DF_TOKENS" ;;
        delete) [[ -n $3 ]] && unset "$3" ;;
      esac ;;
  esac
  return $rc
}

alias dotfiles-update='dotfiles update'
alias dotfiles-check='dotfiles check'
alias dotfiles-install-requirements='dotfiles modules'
alias dotfiles-help='dotfiles help'

# One-shot hook: interactive questions are only allowed once the first prompt is shown.
# A zle line-init widget, not precmd: p10k instant prompt still redirects stdin/stdout (and later
# erases the screen) during the first precmd; by line-init it has handed the terminal back.
# Widgets get stdin from /dev/null, so the terminal is opened explicitly, and only if usable.
# Reloads the shell when the user accepted the proposed update.
_df_first_prompt() {
  add-zle-hook-widget -d line-init _df_first_prompt
  { : </dev/tty >/dev/tty } 2>/dev/null || return 0
  zle -I
  local REPLY
  _df_first_prompt_run
  [[ $REPLY == update ]] && exec zsh </dev/tty >/dev/tty 2>&1
  [[ $REPLY == modules ]] && print -r -- "$("$DF_DIR/bin/dotfiles" _tr 'Open a new terminal to load the new modules.')" >/dev/tty
  zle reset-prompt
  return 0
}

# _df_first_prompt_run: runs _first-prompt on the terminal; REPLY = update, modules or empty.
_df_first_prompt_run() {
  local before enabled
  before=$(git -C "$DF_DIR" rev-parse HEAD 2>/dev/null)
  enabled=$(cat "$DF_CONFIG/modules.enabled" 2>/dev/null)
  "$DF_DIR/bin/dotfiles" _first-prompt </dev/tty >/dev/tty 2>&1
  REPLY=
  if [[ -n $before && $before != $(git -C "$DF_DIR" rev-parse HEAD 2>/dev/null) ]]; then
    REPLY=update
  elif [[ $enabled != "$(cat "$DF_CONFIG/modules.enabled" 2>/dev/null)" ]]; then
    REPLY=modules
  fi
}

if [[ -o interactive ]]; then
  if [[ -o zle ]]; then
    autoload -Uz add-zle-hook-widget
    add-zle-hook-widget line-init _df_first_prompt
  else
    # No zle (unsetopt zle, Emacs M-x shell): no line-init, so fall back to a one-shot precmd.
    # Same terminal handling as the widget (p10k may park the real fds); no exec, just a hint.
    _df_first_prompt_precmd() {
      precmd_functions=(${precmd_functions:#_df_first_prompt_precmd})
      { : </dev/tty >/dev/tty } 2>/dev/null || return 0
      local REPLY
      _df_first_prompt_run
      case $REPLY in
        update) print -r -- "$("$DF_DIR/bin/dotfiles" _tr 'Open a new terminal to load the update.')" >/dev/tty ;;
        modules) print -r -- "$("$DF_DIR/bin/dotfiles" _tr 'Open a new terminal to load the new modules.')" >/dev/tty ;;
      esac
      return 0
    }
    precmd_functions+=(_df_first_prompt_precmd)
  fi
  "$DF_DIR/bin/dotfiles" _check-bg >/dev/null 2>&1 &!
fi
