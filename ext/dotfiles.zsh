# dotfiles wrapper: runs the CLI, then applies what only the current shell can do.
dotfiles() {
  local before after rc enabled
  before=$(git -C "$DF_DIR" rev-parse HEAD 2>/dev/null)
  [[ $1 == modules ]] && enabled=$(cat "$DF_CONFIG/modules.enabled" 2>/dev/null)
  "$DF_DIR/bin/dotfiles" "$@"; rc=$?
  [[ $1 == modules ]] || (( rc == 0 )) || return $rc
  case $1 in
    update|rollback)
      after=$(git -C "$DF_DIR" rev-parse HEAD 2>/dev/null)
      [[ -n $before && $before != $after && -o interactive ]] && exec zsh ;;
    modules)
      [[ $enabled != "$(cat "$DF_CONFIG/modules.enabled" 2>/dev/null)" && -o interactive ]] && exec zsh ;;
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
  local before enabled
  before=$(git -C "$DF_DIR" rev-parse HEAD 2>/dev/null)
  enabled=$(cat "$DF_CONFIG/modules.enabled" 2>/dev/null)
  zle -I
  "$DF_DIR/bin/dotfiles" _first-prompt </dev/tty >/dev/tty 2>&1
  if [[ -n $before && $before != $(git -C "$DF_DIR" rev-parse HEAD 2>/dev/null) ]]; then
    exec zsh </dev/tty >/dev/tty 2>&1
  fi
  [[ $enabled == "$(cat "$DF_CONFIG/modules.enabled" 2>/dev/null)" ]] \
    || print -r -- "Ouvrez un nouveau terminal pour charger les nouveaux modules." >/dev/tty
  zle reset-prompt
  return 0
}

if [[ -o interactive ]]; then
  if [[ -o zle ]]; then
    autoload -Uz add-zle-hook-widget
    add-zle-hook-widget line-init _df_first_prompt
  else
    # No zle (unsetopt zle, Emacs M-x shell): no line-init, so fall back to a one-shot precmd.
    _df_first_prompt_precmd() {
      precmd_functions=(${precmd_functions:#_df_first_prompt_precmd})
      _df_real_tty 0 && _df_real_tty 1 && "$DF_DIR/bin/dotfiles" _first-prompt
    }
    precmd_functions+=(_df_first_prompt_precmd)
  fi
  "$DF_DIR/bin/dotfiles" _check-bg >/dev/null 2>&1 &!
fi
