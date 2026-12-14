_dotfiles_welcome() {
  local cols="${COLUMNS:-80}"
  local pad=$(( cols / 4 ))
  fortune ~/.local/share/fortunes-kaamelott/fortunes-kaamelott 2>/dev/null \
    | ponysay 2>/dev/null \
    | sed "s/^/$(printf '%*s' "$pad" '')/"
}
[[ -o interactive ]] && _df_real_tty 0 && _df_real_tty 1 && _dotfiles_welcome
