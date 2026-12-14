# Release check, update, rollback, release. Sourced after common.sh; bash 3.2 compatible.
# Invariants: never detach HEAD, never move it backwards outside a rollback, never touch a dirty tree
# or commits that exist nowhere else.

_df_git() { git -C "$DF_DIR" "$@"; }

# State file $DF_STATE/state: key=value lines (last_check, snooze_until).
_df_state_get() { sed -n "s/^$1=//p" "$DF_STATE/state" 2>/dev/null | tail -n1; }
_df_state_set() {
  mkdir -p "$DF_STATE" || return 1
  { grep -v "^$1=" "$DF_STATE/state" 2>/dev/null; printf '%s=%s\n' "$1" "$2"; } > "$DF_STATE/state.tmp" \
    && mv "$DF_STATE/state.tmp" "$DF_STATE/state"
}

_df_interval() { printf '%s\n' "${DOTFILES_CHECK_INTERVAL:-86400}"; }

# Highest vX.Y.Z tag, empty if none. Other tag shapes are ignored (df_semver_gt needs numbers).
df_latest_tag() {
  local t best=
  for t in $(_df_git tag -l 'v*' 2>/dev/null | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$'); do
    if [ -z "$best" ] || df_semver_gt "$t" "$best"; then best=$t; fi
  done
  [ -z "$best" ] || printf '%s\n' "$best"
}

# Internal: lets install.sh reuse df_latest_tag before it can source lib/ itself.
df_cmd__latest_tag() { df_latest_tag; }

# Prints the latest tag iff HEAD can fast-forward to it (not contained in HEAD, HEAD contained in it).
df_release_available() {
  local tag
  tag=$(df_latest_tag)
  [ -n "$tag" ] || return 1
  _df_git merge-base --is-ancestor "refs/tags/$tag" HEAD 2>/dev/null && return 1
  _df_git merge-base --is-ancestor HEAD "refs/tags/$tag" 2>/dev/null || return 1
  printf '%s\n' "$tag"
}

_df_current_version() { _df_git describe --tags --abbrev=0 HEAD 2>/dev/null || _df_git rev-parse --short HEAD; }

# _df_show_release TAG: current → new, then the changelog.
_df_show_release() {
  local log
  df_info "Nouvelle version des dotfiles : $(_df_current_version) → $1"
  log=$(_df_git log --oneline "HEAD..refs/tags/$1")
  [ -n "$log" ] || log=$(_df_git tag -l --format='%(contents)' "$1")
  printf '%s\n' "$log" | sed 's/^/  /'
}

df_cmd__check_bg() {
  local now last
  now=$(date +%s); last=$(_df_state_get last_check)
  [ $((now - ${last:-0})) -ge "$(_df_interval)" ] || return 0
  _df_state_set last_check "$now" 2>/dev/null
  # Detached and silent; BatchMode so a passphrase prompt can never appear in the user's terminal.
  ( GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh} -o BatchMode=yes" \
      git -C "$DF_DIR" fetch --tags --quiet origin </dev/null >/dev/null 2>&1 & ) >/dev/null 2>&1
  return 0
}

df_cmd__first_prompt() {
  local tag now snooze ans reason
  # DOTFILES_ASSUME stands in for the terminal in tests.
  df_is_tty || [ -n "${DOTFILES_ASSUME:-}" ] || return 0
  df_modules_migrate
  if [ -n "$(df_modules_new)" ]; then
    df_info "Nouveaux modules disponibles"
    df_modules_select_install --new || df_warn "Modules : rien d'installé ou installation partielle (« dotfiles modules » pour reprendre)."
  fi
  tag=$(df_release_available) || return 0
  now=$(date +%s); snooze=$(_df_state_get snooze_until)
  [ "$now" -ge "${snooze:-0}" ] || return 0
  reason=$(_df_update_blocker)
  if [ -n "$reason" ]; then
    df_info "Release $tag disponible (mise à jour impossible : $reason)"
    _df_state_set snooze_until $((now + $(_df_interval)))
    return 0
  fi
  _df_show_release "$tag"
  printf 'Mettre à jour maintenant ? [o/N/p=plus tard] ' >&2
  case "${DOTFILES_ASSUME:-}" in
    yes) ans=o ;; no) ans=n ;; later) ans=p ;;
    *) ans= ;;
  esac
  if [ -n "$ans" ]; then printf '%s\n' "$ans" >&2; elif df_is_tty; then read -r ans </dev/tty; else printf '\n' >&2; fi
  case "$ans" in
    o|O|oui|y|Y|yes) ( df_cmd_update --yes ) ;;
    p|P|plus*|later) _df_state_set snooze_until $((now + $(_df_interval))); df_info "D'accord, je reproposerai plus tard." ;;
  esac
  return 0
}

# _df_tree_clean: tracked changes and untracked files (outside .gitignore) both count.
_df_tree_clean() {
  local st
  st=$(_df_git status --porcelain --untracked-files=normal) || { df_err "$DF_DIR n'est pas un dépôt git lisible : vérifiez DOTFILES_DIR."; return 1; }
  [ -z "$st" ] && return 0
  df_err "Le dépôt $DF_DIR a des modifications non commitées :"
  printf '%s\n' "$st" | sed 's/^/  /' >&2
  df_err "Commitez-les ou mettez-les de côté, puis relancez. Rien n'a été modifié."
  return 1
}

# _df_update_blocker: one line saying why an update cannot run now, nothing when it can.
_df_update_blocker() {
  local st
  st=$(_df_git status --porcelain --untracked-files=normal 2>/dev/null) || { echo "dépôt git illisible"; return 0; }
  [ -z "$st" ] || { echo "modifications non commitées"; return 0; }
  _df_git symbolic-ref -q HEAD >/dev/null || { echo "HEAD détachée"; return 0; }
  if _df_git rev-parse -q --verify '@{u}' >/dev/null 2>&1 && [ -n "$(_df_git rev-list -n 1 '@{u}..HEAD')" ]; then
    echo "commits locaux non poussés"
  fi
}

_df_update_preconditions() {
  local reason
  reason=$(_df_update_blocker)
  [ -n "$reason" ] || return 0
  df_err "Mise à jour impossible : $reason dans $DF_DIR. Rien n'a été modifié."
  case "$reason" in
    modif*) _df_git status --short --untracked-files=normal | sed 's/^/  /' >&2
            df_err "Commitez-les ou mettez-les de côté, puis relancez." ;;
    HEAD*) df_err "Revenez sur une branche (git switch master) puis relancez." ;;
    commits*) _df_git log --oneline '@{u}..HEAD' | sed 's/^/  /' >&2
              df_err "Poussez-les (git push) puis relancez." ;;
    *) df_err "Vérifiez DOTFILES_DIR." ;;
  esac
  return 1
}

_df_backups_dir() { printf '%s\n' "$DF_STATE/backups"; }
# Names sort chronologically: YYYYmmdd-HHMMSS, then -01, -02... within the same second.
_df_backup_names() { ls -1 "$(_df_backups_dir)" 2>/dev/null | LC_ALL=C sort; }
_df_latest_backup() { local n; n=$(_df_backup_names | tail -n1); [ -z "$n" ] || printf '%s/%s\n' "$(_df_backups_dir)" "$n"; }

# Files linked into $HOME: the backup holds the resolved content, plus the link itself if it was one.
_df_linked_files() { printf '%s\n' .zshrc .gitconfig; }

# df_backup: print the new backup dir. Keeps the 5 newest.
df_backup() {
  local base dir n=0 f old
  base="$(_df_backups_dir)/$(date +%Y%m%d-%H%M%S)"; dir=$base
  while [ -e "$dir" ]; do n=$((n + 1)); dir=$(printf '%s-%02d' "$base" "$n"); done
  ( umask 077; mkdir -p "$dir/links" ) || return 1
  _df_git rev-parse HEAD > "$dir/sha" || return 1
  [ ! -d "$DF_CONFIG" ] || cp -R "$DF_CONFIG" "$dir/config" || return 1
  if [ -f "$DF_TOKENS" ]; then cp "$DF_TOKENS" "$dir/tokens" && chmod 600 "$dir/tokens" || return 1; fi
  for f in $(_df_linked_files); do
    [ -e "$HOME/$f" ] || [ -L "$HOME/$f" ] || continue
    [ ! -L "$HOME/$f" ] || readlink "$HOME/$f" > "$dir/links/$f.symlink"
    [ ! -e "$HOME/$f" ] || cp -L "$HOME/$f" "$dir/links/$f" || return 1
  done
  _df_backup_names | sed -n '1!G;h;$p' | tail -n +6 | while read -r old; do rm -rf "$(_df_backups_dir)/$old"; done
  printf '%s\n' "$dir"
}

# _df_keep_current CURRENT BACKUP_COPY: before a restore overwrites CURRENT, keep it as
# BACKUP_COPY.before-rollback (inside the 700 backup dir) when it differs from the backup copy.
_df_keep_current() {
  local dest="$2.before-rollback"
  [ -e "$1" ] || return 0
  diff -r -q "$1" "$2" >/dev/null 2>&1 && return 0
  [ ! -e "$dest" ] || dest="$dest-$(date +%Y%m%d-%H%M%S)"
  cp -RL "$1" "$dest" && chmod -R go-rwx "$dest" || return 1
  df_warn "État actuel de $1 conservé dans $dest"
}

# _df_restore BACKUP_DIR: put back the copied files, keeping what changed since the backup.
_df_restore() {
  local bk=$1 f
  if [ -d "$bk/config" ]; then
    _df_keep_current "$DF_CONFIG" "$bk/config" && rm -rf "$DF_CONFIG" && cp -R "$bk/config" "$DF_CONFIG" || return 1
  fi
  if [ -f "$bk/tokens" ]; then
    _df_keep_current "$DF_TOKENS" "$bk/tokens" && cp "$bk/tokens" "$DF_TOKENS" && chmod 600 "$DF_TOKENS" || return 1
  fi
  for f in $(_df_linked_files); do
    # A symlink's content is the repo's, already reset; only a real file can hold local edits.
    [ -L "$HOME/$f" ] || [ ! -f "$bk/links/$f" ] || _df_keep_current "$HOME/$f" "$bk/links/$f" || return 1
    if [ -f "$bk/links/$f.symlink" ]; then ln -sfn "$(cat "$bk/links/$f.symlink")" "$HOME/$f"
    elif [ -f "$bk/links/$f" ]; then rm -f "$HOME/$f" && cp "$bk/links/$f" "$HOME/$f"; fi
  done
}

df_cmd_rollback() {
  local bk=${1:-} sha short lost
  [ -z "$bk" ] || [ -d "$bk" ] || bk="$(_df_backups_dir)/$bk"
  [ -n "$bk" ] || bk=$(_df_latest_backup)
  if [ -z "$bk" ] || [ ! -f "$bk/sha" ]; then
    df_err "Aucune sauvegarde trouvée${bk:+ dans $bk} : rien à restaurer. Une sauvegarde est créée à chaque « dotfiles update »."
    exit 1
  fi
  sha=$(cat "$bk/sha"); short=$(_df_git rev-parse --short "$sha" 2>/dev/null || printf '%s' "$sha")
  _df_tree_clean || exit 1
  _df_git merge-base --is-ancestor "$sha" HEAD 2>/dev/null \
    || { df_err "Le commit sauvegardé $short n'est pas un ancêtre de HEAD : retour arrière refusé (des commits seraient perdus)."; exit 1; }
  lost=$(_df_git log --oneline "$sha..HEAD" --not --remotes --tags)
  if [ -n "$lost" ]; then
    df_err "Ces commits n'existent qu'ici et seraient perdus par le retour arrière :"
    printf '%s\n' "$lost" | sed 's/^/  /' >&2
    df_err "Poussez-les (git push) ou déplacez-les sur une autre branche, puis relancez. Rien n'a été modifié."
    exit 1
  fi
  _df_git reset --hard --quiet "$sha" || { df_err "git reset a échoué dans $DF_DIR (voir le message ci-dessus)."; exit 1; }
  _df_restore "$bk" || df_warn "Restauration incomplète des fichiers : copies disponibles dans $bk"
  df_ok "Retour à $short"
}

# Internal, run by `update` from the NEW checkout right after the merge, so the steps use the
# released code. Contract kept across versions: non-zero = the update failed and is rolled back.
df_cmd__post_update() {
  local rc
  df_link || { df_err "Impossible de créer les liens dans $HOME."; return 1; }
  df_ensure_local_files || { df_err "Impossible de créer les fichiers locaux (~/.zshrc.local, ~/.gitconfig.local)."; return 1; }
  ( df_cmd_var sync ); rc=$?
  case "$rc" in
    0) ;;
    3) df_warn "Mise à jour poursuivie malgré les valeurs compromises signalées ci-dessus." ;;
    *) return 1 ;;
  esac
  # Module steps never fail the update.
  df_modules_migrate
  df_modules_select_install --new || df_warn "Modules : rien d'installé ou installation partielle (« dotfiles modules » pour reprendre)."
  return 0
}

# _df_apply_update TAG: merge, then the follow-up steps in a fresh process from the new code.
# 2 = the merge itself failed: HEAD was not moved by us, so there is nothing to roll back.
_df_apply_update() {
  _df_git merge --ff-only --quiet "refs/tags/$1" || return 2
  if [ -n "${DOTFILES_TEST_FAIL_AFTER_MERGE:-}" ]; then df_err "Échec simulé après le merge (DOTFILES_TEST_FAIL_AFTER_MERGE)."; return 1; fi
  "$DF_DIR/bin/dotfiles" _post-update
}

df_cmd_update() {
  local yes= tag bk rc
  case "${1:-}" in
    '') ;; --yes|-y) yes=1 ;;
    *) df_err "Option inconnue : $1. Usage : dotfiles update [--yes]"; exit 2 ;;
  esac
  _df_git fetch --tags --quiet origin \
    || { df_err "git fetch a échoué : dépôt distant injoignable. Vérifiez le réseau puis relancez « dotfiles update »."; exit 1; }
  _df_update_preconditions || exit 1
  if ! tag=$(df_release_available); then df_ok "Déjà à jour ($(_df_current_version))."; exit 0; fi
  _df_show_release "$tag"
  if [ -z "$yes" ]; then
    if ! df_is_tty && [ -z "${DOTFILES_ASSUME:-}" ]; then
      df_err "Pas de terminal pour confirmer : relancez avec « dotfiles update --yes ». Rien n'a été modifié."; exit 1
    fi
    df_confirm "Mettre à jour vers $tag ?" n || { df_info "Annulé, rien n'a été modifié."; exit 0; }
  fi
  bk=$(df_backup) || { df_err "Sauvegarde impossible dans $(_df_backups_dir) : mise à jour annulée, rien n'a été modifié."; exit 1; }
  _df_apply_update "$tag"; rc=$?
  if [ "$rc" -eq 2 ]; then
    # Rolling back here could undo an update another terminal just made (index.lock race).
    df_err "git merge vers $tag a échoué (voir le message ci-dessus) : vérifiez « git status » dans $DF_DIR, puis relancez « dotfiles update »."
    exit 1
  elif [ "$rc" -ne 0 ]; then
    df_err "Échec de la mise à jour vers $tag : retour automatique à l'état précédent."
    ( df_cmd_rollback "$bk" ) || df_err "Le retour automatique a échoué : lancez « dotfiles rollback $bk »."
    exit 1
  fi
  df_ok "Dotfiles à jour : $tag (sauvegarde : $bk)."
}

df_cmd_release() {
  local v=${1:-} tag prev log
  v=${v#v}
  printf '%s\n' "$v" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' \
    || { df_err "Version invalide : « ${1:-} ». Format attendu : X.Y.Z (ex. dotfiles release 1.2.0)."; exit 2; }
  tag=v$v; prev=$(df_latest_tag)
  if [ -n "$prev" ] && ! df_semver_gt "$tag" "$prev"; then df_err "$tag doit être supérieure à la dernière release $prev."; exit 1; fi
  _df_tree_clean || exit 1
  _df_git rev-parse -q --verify '@{u}' >/dev/null 2>&1 \
    || { df_err "La branche courante n'a pas d'amont : poussez-la d'abord (git push -u origin HEAD)."; exit 1; }
  [ "$(_df_git rev-parse '@{u}')" = "$(_df_git rev-parse HEAD)" ] \
    || { df_err "La branche n'est pas identique à son amont : faites git push (ou git pull) puis relancez."; exit 1; }
  log=$(_df_git log --oneline ${prev:+"refs/tags/$prev..HEAD"})
  [ -n "$log" ] || { df_err "Aucun commit depuis $prev : rien à publier."; exit 1; }
  printf 'dotfiles %s\n\n%s\n' "$tag" "$log" | _df_git tag -a "$tag" -F - \
    || { df_err "Création du tag $tag impossible (voir le message ci-dessus)."; exit 1; }
  _df_git push --quiet origin "refs/tags/$tag" \
    || { df_err "Push du tag impossible. Le tag existe en local : git push origin $tag"; exit 1; }
  df_ok "Tag $tag publié."
  if command -v gh >/dev/null 2>&1; then
    (cd "$DF_DIR" && gh release create "$tag" --notes-from-tag) \
      || df_warn "Release GitHub non créée (gh a échoué) : gh release create $tag --notes-from-tag"
  fi
}
