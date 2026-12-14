[[ -o zle && -t 0 ]] || return 0 # widgets need a usable zle (see fzf.zsh)
command -v atuin >/dev/null && eval "$(atuin init zsh --disable-up-arrow)"
