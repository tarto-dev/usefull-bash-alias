_dotfiles_welcome() {
  local cols="${COLUMNS:-80}"
  local pad=$(( cols / 4 ))
  fortune ~/.local/share/fortunes-kaamelott/fortunes-kaamelott 2>/dev/null \
    | ponysay 2>/dev/null \
    | sed "s/^/$(printf '%*s' "$pad" '')/"
}
[[ -o interactive ]] && _dotfiles_welcome
