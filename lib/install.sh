# Links and local files the dotfiles need in $HOME. Sourced; bash 3.2 compatible.

# _df_link_one SRC DEST: a real file at DEST is moved aside to DEST.bak-<stamp>, never overwritten.
_df_link_one() {
  local bak
  if [ -e "$2" ] && [ ! -L "$2" ]; then
    bak="$2.bak-$(date +%Y%m%d-%H%M%S)"
    mv "$2" "$bak" || return 1
    df_warn "%s existed: moved to %s" "$2" "$bak"
  fi
  ln -sfn "$1" "$2"
}

df_link() {
  _df_link_one "$DF_DIR/zsh/.zshrc" "$HOME/.zshrc" && _df_link_one "$DF_DIR/git/.gitconfig" "$HOME/.gitconfig"
}

# Unversioned per-machine files: created once, never overwritten.
df_ensure_local_files() {
  [ -e "$HOME/.zshrc.local" ] || cat > "$HOME/.zshrc.local" <<'EOF'
# Local zsh overrides for this machine: not versioned, never overwritten by dotfiles.
# Secrets go in ~/.dotfiles-tokens (dotfiles var add KEY), not here.
EOF
  [ -e "$HOME/.gitconfig.local" ] || cat > "$HOME/.gitconfig.local" <<'EOF'
# Local git overrides — not versioned
# Uncomment and fill to override .gitconfig values
# [user]
# 	email = perso@example.com
# 	name = Your Name
EOF
  [ -e "$DF_DIR/ssh/aliases.zsh" ] || { mkdir -p "$DF_DIR/ssh" && : > "$DF_DIR/ssh/aliases.zsh"; }
}

# First install (or reinstall): links, local files, tokens file, module checklist, login shell.
# Every step after the links is best effort: the install goes on and says what to redo.
df_cmd_install() {
  local rc zsh_path
  df_link || { df_err "Cannot create the links in %s." "$HOME"; return 1; }
  df_ok "Links created (~/.zshrc, ~/.gitconfig)"
  df_ensure_local_files || { df_err "Cannot create the local files."; return 1; }
  ( df_cmd_var sync ); rc=$?
  case "$rc" in
    0) ;;
    3) df_warn "Compromised values reported above: fix them in %s." "$DF_TOKENS" ;;
    *) df_warn "Token file not initialised (run \"dotfiles var sync\" to retry)." ;;
  esac
  df_modules_select --all || df_warn "No module changed: the install goes on with the modules already enabled."
  # shellcheck disable=SC2046
  df_modules_install $(df_modules_enabled) || df_warn "Some modules did not install (\"dotfiles doctor\" for details)."
  zsh_path=$(command -v zsh 2>/dev/null)
  if [ -n "$zsh_path" ] && [ "$(basename "${SHELL:-}")" != zsh ] \
    && df_confirm "$(df_t "Make zsh your login shell?")" y; then
    chsh -s "$zsh_path" || df_warn "chsh failed: run \"chsh -s %s\" yourself." "$zsh_path"
  fi
  df_ok "Install complete"
  df_info "Next: open a new terminal, then add your tokens with \"dotfiles var add NAME\"."
  df_info "Settings: \"dotfiles modules\" (modules), \"dotfiles update\" (updates), \"p10k configure\" (theme)."
}
