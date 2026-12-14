# Key bindings need a usable zle: -o zle alone stays true in `zsh -i -c` without a tty.
[[ -o zle ]] && _df_real_tty 0 || return 0
# fzf --zsh exists since 0.48; fall back for older distro packages.
if fzf --zsh &>/dev/null; then
  eval "$(fzf --zsh)"
elif [[ -f /usr/share/doc/fzf/examples/key-bindings.zsh ]]; then
  source /usr/share/doc/fzf/examples/key-bindings.zsh
  [[ -f /usr/share/doc/fzf/examples/completion.zsh ]] && source /usr/share/doc/fzf/examples/completion.zsh
elif [[ -f ~/.fzf.zsh ]]; then
  source ~/.fzf.zsh
fi
