[[ -o zle ]] && _df_real_tty 0 || return 0 # widgets need a usable zle (see fzf.zsh)
command -v atuin >/dev/null && eval "$(atuin init zsh --disable-up-arrow)"
