# dotfiles uninstall: undoes the install in $HOME, restores backups, optionally deletes the repo.
# Sourced; bash 3.2 compatible.

# _df_un_real PATH: physical path of PATH, symlinks followed (PATH itself may not exist).
_df_un_real() {
  local p=$1 t n=0
  while [ -L "$p" ] && [ "$n" -lt 40 ]; do
    t=$(readlink "$p"); n=$((n + 1))
    case "$t" in /*) p=$t ;; *) p=$(dirname "$p")/$t ;; esac
  done
  if [ -d "$p" ]; then (cd -P "$p" 2>/dev/null && pwd)
  else t=$(cd -P "$(dirname "$p")" 2>/dev/null && pwd) && printf '%s/%s\n' "${t%/}" "$(basename "$p")"; fi
}

# _df_un_inside FILE DIR: status 0 iff FILE resolves inside DIR.
_df_un_inside() {
  local f d
  f=$(_df_un_real "$1"); d=$(_df_un_real "$2")
  [ -n "$f" ] && [ -n "$d" ] || return 1
  case "$f" in "$d"/*) return 0 ;; *) return 1 ;; esac
}

# _df_un_ours DEST: status 0 iff DEST is a symlink pointing into $DF_DIR.
_df_un_ours() {
  [ -L "$1" ] || return 1
  case "$(readlink "$1")" in "$DF_DIR"/*) return 0 ;; *) return 1 ;; esac
}

# _df_un_backup NAME [dirs]: newest backup of ~/NAME, from the newest stamped
# ~/.dotfiles_backup_* dir that holds it, else (unless "dirs") the newest ~/NAME.bak-<stamp>.
# Glob results are sorted and stamps sort by date, so the last match is the newest.
_df_un_backup() {
  local d c=
  for d in "$HOME"/.dotfiles_backup_[0-9]*; do
    if [ -d "$d" ] && { [ -e "$d/$1" ] || [ -L "$d/$1" ]; }; then c=$d/$1; fi
  done
  if [ -z "$c" ] && [ "${2:-}" != dirs ]; then
    for d in "$HOME/$1".bak-[0-9]*; do if [ -e "$d" ] || [ -L "$d" ]; then c=$d; fi; done
  fi
  [ -n "$c" ] && printf '%s\n' "$c"
}

# _df_un_restore SRC DEST: copy SRC back to DEST (the backup stays), never over an existing file.
_df_un_restore() {
  if [ -e "$2" ] || [ -L "$2" ]; then
    df_warn "$2 existe déjà : non écrasé, la sauvegarde reste dans $1."
  elif _df_un_ours "$1"; then
    df_warn "$1 est un lien vers les dotfiles : non restauré."
  elif cp -pR "$1" "$2"; then
    df_ok "$2 restauré depuis $1"
  else
    df_err "Impossible de restaurer $1 vers $2 : copiez-le à la main."
  fi
}

# _df_un_prepare_delete: status 0 iff DF_DIR, DF_CONFIG and DF_STATE may be deleted.
# Saves non-empty SSH aliases to $1 first. Prints the reason when refusing.
_df_un_prepare_delete() {
  local real f d
  real=$(_df_un_real "$DF_DIR")
  if [ -z "$real" ] || [ "$real" = / ] || [ "$real" = "$(_df_un_real "$HOME")" ] \
    || [ ! -f "$real/lib/uninstall.sh" ] || [ ! -e "$real/.git" ] \
    || [ -z "${DF_ROOT:-}" ] || [ "$real" != "$(_df_un_real "$DF_ROOT")" ]; then
    df_err "$DF_DIR n'est pas le dépôt dotfiles en cours d'exécution : rien n'est supprimé, vérifiez DOTFILES_DIR."
    return 1
  fi
  for f in "$DF_TOKENS" "$HOME/.zshrc.local" "$HOME/.gitconfig.local"; do
    [ -e "$f" ] || continue
    for d in "$DF_DIR" "$DF_CONFIG" "$DF_STATE"; do
      if _df_un_inside "$f" "$d"; then
        df_err "$f se trouve dans $d : rien n'est supprimé. Déplacez-le hors de $d, puis relancez."
        return 1
      fi
    done
  done
  [ -s "$DF_DIR/ssh/aliases.zsh" ] || return 0
  if [ -e "$1" ] || [ -L "$1" ]; then
    cmp -s "$DF_DIR/ssh/aliases.zsh" "$1" && return 0
    df_err "$1 existe déjà : vos alias SSH ne peuvent pas y être copiés, rien n'est supprimé. Renommez-le, puis relancez."
    return 1
  fi
  cp -p "$DF_DIR/ssh/aliases.zsh" "$1" || { df_err "Impossible de copier vos alias SSH vers $1 : rien n'est supprimé."; return 1; }
  df_ok "Alias SSH copiés vers $1"
}

df_cmd_uninstall() {
  local f src lost real keep_ssh="$HOME/.dotfiles-ssh-aliases.zsh" rc=0
  if [ -z "${DOTFILES_ASSUME:-}" ] && ! df_is_tty; then
    df_warn "Pas de terminal : désinstallation refusée, rien n'a été modifié. Relancez avec DOTFILES_ASSUME=yes pour confirmer sans question."
    return 1
  fi

  df_info "La désinstallation va :"
  for f in .zshrc .gitconfig; do
    if _df_un_ours "$HOME/$f"; then
      df_info "  - supprimer le lien ~/$f et restaurer votre ancien fichier s'il a été sauvegardé"
    elif [ -e "$HOME/$f" ] || [ -L "$HOME/$f" ]; then
      df_info "  - laisser ~/$f tel quel (ce n'est pas un lien vers $DF_DIR)"
    fi
  done
  df_info "  - restaurer ~/.bashrc, ~/.bash_profile... depuis ~/.dotfiles_backup_* s'ils sont absents"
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
    if src=$(_df_un_backup "$f"); then _df_un_restore "$src" "$HOME/$f"; fi
  done
  # install.sh also moved these aside; bring them back when nothing has replaced them.
  for f in .bashrc .bash_profile .bash_aliases .bash_functions; do
    if src=$(_df_un_backup "$f" dirs); then _df_un_restore "$src" "$HOME/$f"; fi
  done

  # What deleting DF_DIR would lose, shown before the question.
  if git -C "$DF_DIR" rev-parse --git-dir >/dev/null 2>&1; then
    [ -z "$(git -C "$DF_DIR" status --porcelain --untracked-files=no)" ] \
      || df_warn "$DF_DIR contient des modifications non commitées : elles seront perdues s'il est supprimé."
    [ -z "$(git -C "$DF_DIR" log --branches --not --remotes --oneline 2>/dev/null)" ] \
      || df_warn "$DF_DIR contient des commits non poussés : ils seront perdus s'il est supprimé."
    [ -z "$(git -C "$DF_DIR" stash list 2>/dev/null)" ] \
      || df_warn "$DF_DIR contient des stash git : ils seront perdus s'il est supprimé."
    lost=$(git -C "$DF_DIR" status --porcelain --ignored --untracked-files=all 2>/dev/null \
      | sed -n 's/^?? //p; s/^!! //p' | grep -Ev '^ssh/aliases\.zsh$|(^|/)\.DS_Store$')
    if [ -n "$lost" ]; then
      src=
      while IFS= read -r f; do src="$src
  $DF_DIR/$f"; done <<EOF
$lost
EOF
      df_warn "Fichiers non versionnés qui seront perdus si $DF_DIR est supprimé :$src"
    fi
  fi
  [ ! -s "$DF_DIR/ssh/aliases.zsh" ] || df_info "Vos alias SSH ($DF_DIR/ssh/aliases.zsh) seront d'abord copiés vers $keep_ssh."
  df_info "$DF_STATE contient les sauvegardes des mises à jour (utilisées par « dotfiles rollback »)."
  if df_confirm "Supprimer aussi $DF_DIR, $DF_CONFIG et $DF_STATE ?" n; then
    if _df_un_prepare_delete "$keep_ssh"; then
      # DF_DIR last: this script runs from it (bash has already parsed what it needs).
      real=$(_df_un_real "$DF_DIR")
      rm -rf "$DF_CONFIG" "$DF_STATE" && rm -rf "$real" || rc=1
      if [ -L "$DF_DIR" ]; then rm -f "$DF_DIR" || rc=1; fi
      if [ "$rc" -eq 0 ]; then df_ok "Supprimés : $DF_DIR, $DF_CONFIG, $DF_STATE"; else df_err "Suppression incomplète : voir les messages ci-dessus."; fi
    else
      rc=1
    fi
  else
    df_info "Conservés : $DF_DIR, $DF_CONFIG, $DF_STATE."
  fi

  src=
  for f in "$DF_TOKENS" "$HOME/.zshrc.local" "$HOME/.gitconfig.local" "$keep_ssh" "$HOME"/.dotfiles_backup_* "$HOME"/.zshrc.bak-* "$HOME"/.gitconfig.bak-*; do
    if [ -e "$f" ] || [ -L "$f" ]; then src="$src
  $f"; fi
  done
  [ -z "$src" ] || df_info "Fichiers conservés, à supprimer à la main si vous n'en avez plus besoin :$src"
  if [ "$(basename "${SHELL:-}")" = zsh ]; then
    df_info "Votre shell de connexion reste zsh. Pour revenir à bash : chsh -s /bin/bash"
  fi
  # -e follows links: a dangling ~/.zshrc counts as absent.
  [ -e "$HOME/.zshrc" ] || df_warn "~/.zshrc n'existe plus : au prochain lancement, zsh ouvrira son assistant de première configuration."
  df_info "Ouvrez un nouveau terminal."
  return $rc
}
