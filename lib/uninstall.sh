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
    df_warn "%s already exists: not overwritten, the backup stays in %s." "$2" "$1"
  elif _df_un_ours "$1"; then
    df_warn "%s is a link to the dotfiles: not restored." "$1"
  elif cp -pR "$1" "$2"; then
    df_ok "%s restored from %s" "$2" "$1"
  else
    df_err "Cannot restore %s to %s: copy it by hand." "$1" "$2"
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
    df_err "%s is not the running dotfiles repository: nothing deleted, check DOTFILES_DIR." "$DF_DIR"
    return 1
  fi
  for f in "$DF_TOKENS" "$HOME/.zshrc.local" "$HOME/.gitconfig.local"; do
    [ -e "$f" ] || continue
    for d in "$DF_DIR" "$DF_CONFIG" "$DF_STATE"; do
      if _df_un_inside "$f" "$d"; then
        df_err "%s is inside %s: nothing deleted. Move it out of %s, then run again." "$f" "$d" "$d"
        return 1
      fi
    done
  done
  [ -s "$DF_DIR/ssh/aliases.zsh" ] || return 0
  if [ -e "$1" ] || [ -L "$1" ]; then
    cmp -s "$DF_DIR/ssh/aliases.zsh" "$1" && return 0
    df_err "%s already exists: your SSH aliases cannot be copied there, nothing deleted. Rename it, then run again." "$1"
    return 1
  fi
  cp -p "$DF_DIR/ssh/aliases.zsh" "$1" || { df_err "Cannot copy your SSH aliases to %s: nothing deleted." "$1"; return 1; }
  df_ok "SSH aliases copied to %s" "$1"
}

df_cmd_uninstall() {
  local f src lost real keep_ssh="$HOME/.dotfiles-ssh-aliases.zsh" rc=0
  if [ -z "${DOTFILES_ASSUME:-}" ] && ! df_is_tty; then
    df_warn "No terminal: uninstall refused, nothing changed. Run again with DOTFILES_ASSUME=yes to confirm without a question."
    return 1
  fi

  df_info "The uninstall will:"
  for f in .zshrc .gitconfig; do
    if _df_un_ours "$HOME/$f"; then
      df_info "  - remove the link ~/%s and restore your previous file if it was backed up" "$f"
    elif [ -e "$HOME/$f" ] || [ -L "$HOME/$f" ]; then
      df_info "  - leave ~/%s as is (it is not a link into %s)" "$f" "$DF_DIR"
    fi
  done
  df_info "  - restore ~/.bashrc, ~/.bash_profile... from ~/.dotfiles_backup_* if they are missing"
  df_info "  - keep your tokens, ~/.zshrc.local, ~/.gitconfig.local and the backups"
  df_info "A second question will then offer to delete %s." "$DF_DIR"
  df_confirm "$(df_t "Uninstall the dotfiles?")" n || { df_info "Cancelled, nothing changed."; return 0; }

  for f in .zshrc .gitconfig; do
    if ! _df_un_ours "$HOME/$f"; then
      if [ -e "$HOME/$f" ] || [ -L "$HOME/$f" ]; then df_warn "%s is not a link to the dotfiles: kept." "$HOME/$f"; fi
      continue
    fi
    rm "$HOME/$f" || { df_err "Cannot delete %s: check the permissions, then run again." "$HOME/$f"; return 1; }
    df_ok "Link %s removed" "$HOME/$f"
    if src=$(_df_un_backup "$f"); then _df_un_restore "$src" "$HOME/$f"; fi
  done
  # install.sh also moved these aside; bring them back when nothing has replaced them.
  for f in .bashrc .bash_profile .bash_aliases .bash_functions; do
    if src=$(_df_un_backup "$f" dirs); then _df_un_restore "$src" "$HOME/$f"; fi
  done

  # What deleting DF_DIR would lose, shown before the question.
  if git -C "$DF_DIR" rev-parse --git-dir >/dev/null 2>&1; then
    [ -z "$(git -C "$DF_DIR" status --porcelain --untracked-files=no)" ] \
      || df_warn "%s has uncommitted changes: they will be lost if it is deleted." "$DF_DIR"
    [ -z "$(git -C "$DF_DIR" log --branches --not --remotes --oneline 2>/dev/null)" ] \
      || df_warn "%s has unpushed commits: they will be lost if it is deleted." "$DF_DIR"
    [ -z "$(git -C "$DF_DIR" stash list 2>/dev/null)" ] \
      || df_warn "%s has git stashes: they will be lost if it is deleted." "$DF_DIR"
    lost=$(git -C "$DF_DIR" status --porcelain --ignored --untracked-files=all 2>/dev/null \
      | sed -n 's/^?? //p; s/^!! //p' | grep -Ev '^ssh/aliases\.zsh$|(^|/)\.DS_Store$')
    if [ -n "$lost" ]; then
      src=
      while IFS= read -r f; do src="$src
  $DF_DIR/$f"; done <<EOF
$lost
EOF
      df_warn "Untracked files that will be lost if %s is deleted:%s" "$DF_DIR" "$src"
    fi
  fi
  [ ! -s "$DF_DIR/ssh/aliases.zsh" ] || df_info "Your SSH aliases (%s) will be copied to %s first." "$DF_DIR/ssh/aliases.zsh" "$keep_ssh"
  df_info "%s holds the update backups (used by \"dotfiles rollback\")." "$DF_STATE"
  if df_confirm "$(df_t "Also delete %s, %s and %s?" "$DF_DIR" "$DF_CONFIG" "$DF_STATE")" n; then
    if _df_un_prepare_delete "$keep_ssh"; then
      # DF_DIR last: this script runs from it (bash has already parsed what it needs).
      real=$(_df_un_real "$DF_DIR")
      rm -rf "$DF_CONFIG" "$DF_STATE" && rm -rf "$real" || rc=1
      if [ -L "$DF_DIR" ]; then rm -f "$DF_DIR" || rc=1; fi
      if [ "$rc" -eq 0 ]; then df_ok "Deleted: %s, %s, %s" "$DF_DIR" "$DF_CONFIG" "$DF_STATE"; else df_err "Incomplete deletion: see the messages above."; fi
    else
      rc=1
    fi
  else
    df_info "Kept: %s, %s, %s." "$DF_DIR" "$DF_CONFIG" "$DF_STATE"
  fi

  src=
  for f in "$DF_TOKENS" "$HOME/.zshrc.local" "$HOME/.gitconfig.local" "$keep_ssh" "$HOME"/.dotfiles_backup_* "$HOME"/.zshrc.bak-* "$HOME"/.gitconfig.bak-*; do
    if [ -e "$f" ] || [ -L "$f" ]; then src="$src
  $f"; fi
  done
  [ -z "$src" ] || df_info "Files kept, delete them by hand if you no longer need them:%s" "$src"
  if [ "$(basename "${SHELL:-}")" = zsh ]; then
    df_info "Your login shell is still zsh. To go back to bash: chsh -s /bin/bash"
  fi
  # -e follows links: a dangling ~/.zshrc counts as absent.
  [ -e "$HOME/.zshrc" ] || df_warn "~/.zshrc no longer exists: next time, zsh will open its first-run assistant."
  df_info "Open a new terminal."
  return $rc
}
