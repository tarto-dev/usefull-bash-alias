# dotfiles uninstall: undoes the install in $HOME, restores backups, optionally deletes the repo.
# Sourced; bash 3.2 compatible.

# _df_un_last PATH...: print the last existing PATH (glob results are sorted, stamps sort by date).
_df_un_last() {
  local f last=
  for f in "$@"; do if [ -e "$f" ] || [ -L "$f" ]; then last=$f; fi; done
  [ -n "$last" ] && printf '%s\n' "$last"
}

# _df_un_ours DEST: status 0 iff DEST is a symlink pointing into $DF_DIR.
_df_un_ours() {
  [ -L "$1" ] || return 1
  case "$(readlink "$1")" in "$DF_DIR"/*) return 0 ;; *) return 1 ;; esac
}

# _df_un_restore SRC DEST: move SRC back to DEST, never over an existing file.
_df_un_restore() {
  if [ -e "$2" ] || [ -L "$2" ]; then
    df_warn "$2 existe déjà : non écrasé, la sauvegarde reste dans $1."
  elif mv "$1" "$2"; then
    df_ok "$2 restauré depuis $1"
  else
    df_err "Impossible de restaurer $1 vers $2 : copiez-le à la main."
  fi
}

df_cmd_uninstall() {
  local bdir f src rc=0
  if [ -z "${DOTFILES_ASSUME:-}" ] && ! df_is_tty; then
    df_warn "Pas de terminal : désinstallation refusée, rien n'a été modifié. Relancez avec DOTFILES_ASSUME=yes pour confirmer sans question."
    return 1
  fi
  bdir=$(_df_un_last "$HOME"/.dotfiles_backup_*)

  df_info "La désinstallation va :"
  for f in .zshrc .gitconfig; do
    if _df_un_ours "$HOME/$f"; then
      df_info "  - supprimer le lien ~/$f et restaurer votre ancien fichier s'il a été sauvegardé"
    elif [ -e "$HOME/$f" ] || [ -L "$HOME/$f" ]; then
      df_info "  - laisser ~/$f tel quel (ce n'est pas un lien vers $DF_DIR)"
    fi
  done
  [ -z "$bdir" ] || df_info "  - restaurer ~/.bashrc, ~/.bash_profile... depuis $bdir s'ils sont absents"
  df_info "  - conserver vos tokens, ~/.zshrc.local, ~/.gitconfig.local et les sauvegardes"
  df_info "Une seconde question proposera ensuite de supprimer $DF_DIR."
  df_confirm "Désinstaller les dotfiles ?" n || { df_info "Annulé, rien n'a été modifié."; return 0; }

  for f in .zshrc .gitconfig; do
    if ! _df_un_ours "$HOME/$f"; then
      if [ -e "$HOME/$f" ] || [ -L "$HOME/$f" ]; then df_warn "$HOME/$f n'est pas un lien vers les dotfiles : conservé."; fi
      continue
    fi
    rm "$HOME/$f" || { df_err "Impossible de supprimer $HOME/$f : vérifiez les droits, puis relancez."; return 1; }
    df_ok "Lien $HOME/$f supprimé"
    if [ -n "$bdir" ] && { [ -e "$bdir/$f" ] || [ -L "$bdir/$f" ]; }; then
      _df_un_restore "$bdir/$f" "$HOME/$f"
    elif src=$(_df_un_last "$HOME/$f".bak-*); then
      _df_un_restore "$src" "$HOME/$f"
    fi
  done
  # install.sh also moved these aside; bring them back when nothing has replaced them.
  if [ -n "$bdir" ]; then
    for f in .bashrc .bash_profile .bash_aliases .bash_functions; do
      if [ -e "$bdir/$f" ] || [ -L "$bdir/$f" ]; then _df_un_restore "$bdir/$f" "$HOME/$f"; fi
    done
  fi

  if [ -n "$(git -C "$DF_DIR" status --porcelain 2>/dev/null)" ]; then
    df_warn "$DF_DIR contient des modifications non commitées : elles seront perdues s'il est supprimé."
  fi
  df_info "$DF_STATE contient les sauvegardes des mises à jour (utilisées par « dotfiles rollback »)."
  if df_confirm "Supprimer aussi $DF_DIR, $DF_CONFIG et $DF_STATE ?" n; then
    rm -rf "$DF_CONFIG" "$DF_STATE" || rc=1
    # Guard against a stray DOTFILES_DIR. Deleted last: this script runs from it (already parsed).
    if [ "$DF_DIR" = "$HOME" ] || [ ! -f "$DF_DIR/bin/dotfiles" ]; then
      df_err "$DF_DIR ne ressemble pas au dépôt dotfiles (pas de bin/dotfiles) : non supprimé, vérifiez DOTFILES_DIR."; rc=1
    else
      rm -rf "$DF_DIR" || rc=1
    fi
    if [ "$rc" -eq 0 ]; then df_ok "Supprimés : $DF_DIR, $DF_CONFIG, $DF_STATE"; else df_err "Suppression incomplète : voir les messages ci-dessus."; fi
  else
    df_info "Conservés : $DF_DIR, $DF_CONFIG, $DF_STATE."
  fi

  src=
  for f in "$DF_TOKENS" "$HOME/.zshrc.local" "$HOME/.gitconfig.local" "$HOME"/.dotfiles_backup_* "$HOME"/.zshrc.bak-* "$HOME"/.gitconfig.bak-*; do
    if [ -e "$f" ] || [ -L "$f" ]; then src="$src
  $f"; fi
  done
  [ -z "$src" ] || df_info "Fichiers conservés, à supprimer à la main si vous n'en avez plus besoin :$src"
  if [ "$(basename "${SHELL:-}")" = zsh ]; then
    df_info "Votre shell de connexion reste zsh. Pour revenir à bash : chsh -s /bin/bash"
  fi
  if [ ! -e "$HOME/.zshrc" ] && [ ! -L "$HOME/.zshrc" ]; then
    df_warn "~/.zshrc n'existe plus : au prochain lancement, zsh ouvrira son assistant de première configuration."
  fi
  df_info "Ouvrez un nouveau terminal."
  return $rc
}
