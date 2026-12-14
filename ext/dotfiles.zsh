# dotfiles wrapper: runs the CLI, then applies what only the current shell can do.
dotfiles() {
  local before after rc
  before=$(git -C "$DF_DIR" rev-parse HEAD 2>/dev/null)
  "$DF_DIR/bin/dotfiles" "$@"; rc=$?
  (( rc == 0 )) || return $rc
  case $1 in
    update|rollback)
      after=$(git -C "$DF_DIR" rev-parse HEAD 2>/dev/null)
      [[ -n $before && $before != $after && -o interactive ]] && exec zsh ;;
    var)
      case $2 in
        add|update) [[ -f $DF_TOKENS ]] && source "$DF_TOKENS" ;;
        delete) [[ -n $3 ]] && unset "$3" ;;
      esac ;;
  esac
  return 0
}

alias dotfiles-update='dotfiles update'
alias dotfiles-check='dotfiles check'
alias dotfiles-install-requirements='dotfiles modules'
alias dotfiles-help='dotfiles help'

# One-shot hook: interactive questions are only allowed once the first prompt is shown.
# Reloads the shell when the user accepted the proposed update.
_df_first_prompt() {
  add-zsh-hook -d precmd _df_first_prompt
  [[ -o interactive && -t 0 && -t 1 ]] || return 0
  local before
  before=$(git -C "$DF_DIR" rev-parse HEAD 2>/dev/null)
  "$DF_DIR/bin/dotfiles" _first-prompt
  [[ -n $before && $before != $(git -C "$DF_DIR" rev-parse HEAD 2>/dev/null) ]] && exec zsh
  return 0
}

if [[ -o interactive ]]; then
  autoload -Uz add-zsh-hook
  add-zsh-hook precmd _df_first_prompt
  "$DF_DIR/bin/dotfiles" _check-bg >/dev/null 2>&1 &!
fi
