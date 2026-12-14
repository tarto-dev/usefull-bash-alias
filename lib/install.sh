# Links and local files the dotfiles need in $HOME. Sourced; bash 3.2 compatible.

df_link() {
  ln -sfn "$DF_DIR/zsh/.zshrc" "$HOME/.zshrc" && ln -sfn "$DF_DIR/git/.gitconfig" "$HOME/.gitconfig"
}

# Unversioned per-machine files: created once, never overwritten.
df_ensure_local_files() {
  [ -e "$HOME/.zshrc.local" ] || : > "$HOME/.zshrc.local"
  [ -e "$HOME/.gitconfig.local" ] || cat > "$HOME/.gitconfig.local" <<'EOF'
# Local git overrides — not versioned
# Uncomment and fill to override .gitconfig values
# [user]
# 	email = perso@example.com
# 	name = Your Name
EOF
  [ -e "$DF_DIR/ssh/aliases.zsh" ] || { mkdir -p "$DF_DIR/ssh" && : > "$DF_DIR/ssh/aliases.zsh"; }
}
