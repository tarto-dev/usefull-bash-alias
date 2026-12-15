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
  df_info "New dotfiles version: %s → %s" "$(_df_current_version)" "$1"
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
    df_info "New modules available"
    df_modules_select_install --new || df_warn "Modules: nothing installed or partial install (\"dotfiles modules\" to resume)."
  fi
  tag=$(df_release_available) || return 0
  now=$(date +%s); snooze=$(_df_state_get snooze_until)
  [ "$now" -ge "${snooze:-0}" ] || return 0
  reason=$(_df_update_blocker)
  if [ -n "$reason" ]; then
    df_info "Release %s available (cannot update: %s)" "$tag" "$(df_tr "$reason")"
    _df_state_set snooze_until $((now + $(_df_interval)))
    return 0
  fi
  _df_show_release "$tag"
  printf '%s ' "$(df_tr 'Update now? [y/N/l=later]')" >&2
  case "${DOTFILES_ASSUME:-}" in
    yes) ans=o ;; no) ans=n ;; later) ans=p ;;
    *) ans= ;;
  esac
  if [ -n "$ans" ]; then printf '%s\n' "$ans" >&2; elif df_is_tty; then read -r ans </dev/tty; else printf '\n' >&2; fi
  case "$ans" in
    o|O|oui|y|Y|yes) ( df_cmd_update --yes ) ;;
    p|P|plus*|l|L|later) _df_state_set snooze_until $((now + $(_df_interval))); df_info "OK, I will ask again later." ;;
  esac
  return 0
}

# _df_tree_clean: tracked changes and untracked files (outside .gitignore) both count.
_df_tree_clean() {
  local st
  st=$(_df_git status --porcelain --untracked-files=normal) || { df_err "%s is not a readable git repository: check DOTFILES_DIR." "$DF_DIR"; return 1; }
  [ -z "$st" ] && return 0
  df_err "The repository %s has uncommitted changes:" "$DF_DIR"
  printf '%s\n' "$st" | sed 's/^/  /' >&2
  df_err "Commit or stash them, then run again. Nothing changed."
  return 1
}

# _df_update_blocker: one line saying why an update cannot run now, nothing when it can.
_df_update_blocker() {
  local st
  st=$(_df_git status --porcelain --untracked-files=normal 2>/dev/null) || { echo "unreadable git repository"; return 0; }
  [ -z "$st" ] || { echo "uncommitted changes"; return 0; }
  _df_git symbolic-ref -q HEAD >/dev/null || { echo "detached HEAD"; return 0; }
  if _df_git rev-parse -q --verify '@{u}' >/dev/null 2>&1 && [ -n "$(_df_git rev-list -n 1 '@{u}..HEAD')" ]; then
    echo "unpushed local commits"
  fi
}

_df_update_preconditions() {
  local reason
  reason=$(_df_update_blocker)
  [ -n "$reason" ] || return 0
  df_err "Cannot update: %s in %s. Nothing changed." "$(df_tr "$reason")" "$DF_DIR"
  case "$reason" in
    uncommitted*) _df_git status --short --untracked-files=normal | sed 's/^/  /' >&2
            df_err "Commit or stash them, then run again." ;;
    detached*) df_err "Switch back to a branch (git switch master), then run again." ;;
    unpushed*) _df_git log --oneline '@{u}..HEAD' | sed 's/^/  /' >&2
              df_err "Push them (git push), then run again." ;;
    *) df_err "Check DOTFILES_DIR." ;;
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
  df_warn "Current state of %s kept in %s" "$1" "$dest"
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
    if [ -n "$bk" ]; then df_err "No backup found in %s: nothing to restore. Each \"dotfiles update\" creates one." "$bk"
    else df_err "No backup found: nothing to restore. Each \"dotfiles update\" creates one."; fi
    exit 1
  fi
  sha=$(cat "$bk/sha"); short=$(_df_git rev-parse --short "$sha" 2>/dev/null || printf '%s' "$sha")
  _df_tree_clean || exit 1
  _df_git merge-base --is-ancestor "$sha" HEAD 2>/dev/null \
    || { df_err "The saved commit %s is not an ancestor of HEAD: rollback refused (commits would be lost)." "$short"; exit 1; }
  lost=$(_df_git log --oneline "$sha..HEAD" --not --remotes --tags)
  if [ -n "$lost" ]; then
    df_err "These commits exist only here and would be lost by the rollback:"
    printf '%s\n' "$lost" | sed 's/^/  /' >&2
    df_err "Push them (git push) or move them to another branch, then run again. Nothing changed."
    exit 1
  fi
  _df_git reset --hard --quiet "$sha" || { df_err "git reset failed in %s (see the message above)." "$DF_DIR"; exit 1; }
  _df_restore "$bk" || df_warn "Incomplete file restore: copies available in %s" "$bk"
  df_ok "Back to %s" "$short"
}

# Internal, run by `update` from the NEW checkout right after the merge, so the steps use the
# released code. Contract kept across versions: non-zero = the update failed and is rolled back.
df_cmd__post_update() {
  local rc
  df_link || { df_err "Cannot create the links in %s." "$HOME"; return 1; }
  df_ensure_local_files || { df_err "Cannot create the local files (~/.zshrc.local, ~/.gitconfig.local)."; return 1; }
  df_modules_migrate # before the sync, which adds the keys of the enabled modules
  ( df_cmd_var sync ); rc=$?
  case "$rc" in
    0) ;;
    3) df_warn "Update continued despite the compromised values reported above." ;;
    *) df_warn "Token file not initialised (run \"dotfiles var sync\" to retry)." ;;
  esac
  # Neither the tokens nor the module steps fail the update.
  df_modules_select_install --new || df_warn "Modules: nothing installed or partial install (\"dotfiles modules\" to resume)."
  return 0
}

# _df_apply_update TAG: merge, then the follow-up steps in a fresh process from the new code.
# 2 = the merge itself failed: HEAD was not moved by us, so there is nothing to roll back.
_df_apply_update() {
  _df_git merge --ff-only --quiet "refs/tags/$1" || return 2
  if [ -n "${DOTFILES_TEST_FAIL_AFTER_MERGE:-}" ]; then df_err "Simulated failure after the merge (DOTFILES_TEST_FAIL_AFTER_MERGE)."; return 1; fi
  "$DF_DIR/bin/dotfiles" _post-update
}

df_cmd_update() {
  local yes= tag bk rc
  case "${1:-}" in
    '') ;; --yes|-y) yes=1 ;;
    *) df_err "Unknown option: %s. Usage: dotfiles update [--yes]" "$1"; exit 2 ;;
  esac
  _df_git fetch --tags --quiet origin \
    || { df_err "git fetch failed: remote unreachable. Check the network, then run \"dotfiles update\" again."; exit 1; }
  _df_update_preconditions || exit 1
  if ! tag=$(df_release_available); then df_ok "Already up to date (%s)." "$(_df_current_version)"; exit 0; fi
  _df_show_release "$tag"
  if [ -z "$yes" ]; then
    if ! df_is_tty && [ -z "${DOTFILES_ASSUME:-}" ]; then
      df_err "No terminal to confirm: run again with \"dotfiles update --yes\". Nothing changed."; exit 1
    fi
    df_confirm "$(df_t "Update to %s?" "$tag")" n || { df_info "Cancelled, nothing changed."; exit 0; }
  fi
  bk=$(df_backup) || { df_err "Cannot write a backup in %s: update cancelled, nothing changed." "$(_df_backups_dir)"; exit 1; }
  _df_apply_update "$tag"; rc=$?
  if [ "$rc" -eq 2 ]; then
    # Rolling back here could undo an update another terminal just made (index.lock race).
    df_err "git merge to %s failed (see the message above): check \"git status\" in %s, then run \"dotfiles update\" again." "$tag" "$DF_DIR"
    exit 1
  elif [ "$rc" -ne 0 ]; then
    df_err "Update to %s failed: rolling back to the previous state." "$tag"
    ( df_cmd_rollback "$bk" ) || df_err "The automatic rollback failed: run \"dotfiles rollback %s\"." "$bk"
    exit 1
  fi
  df_ok "Dotfiles updated: %s (backup: %s)." "$tag" "$bk"
}

df_cmd_release() {
  local v=${1:-} tag prev log
  v=${v#v}
  printf '%s\n' "$v" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' \
    || { df_err "Invalid version: \"%s\". Expected format: X.Y.Z (e.g. dotfiles release 1.2.0)." "${1:-}"; exit 2; }
  tag=v$v; prev=$(df_latest_tag)
  if [ -n "$prev" ] && ! df_semver_gt "$tag" "$prev"; then df_err "%s must be greater than the latest release %s." "$tag" "$prev"; exit 1; fi
  _df_tree_clean || exit 1
  _df_git rev-parse -q --verify '@{u}' >/dev/null 2>&1 \
    || { df_err "The current branch has no upstream: push it first (git push -u origin HEAD)."; exit 1; }
  [ "$(_df_git rev-parse '@{u}')" = "$(_df_git rev-parse HEAD)" ] \
    || { df_err "The branch differs from its upstream: git push (or git pull), then run again."; exit 1; }
  log=$(_df_git log --oneline ${prev:+"refs/tags/$prev..HEAD"})
  [ -n "$log" ] || { df_err "No commit since %s: nothing to publish." "$prev"; exit 1; }
  printf 'dotfiles %s\n\n%s\n' "$tag" "$log" | _df_git tag -a "$tag" -F - \
    || { df_err "Cannot create the tag %s (see the message above)." "$tag"; exit 1; }
  _df_git push --quiet origin "refs/tags/$tag" \
    || { df_err "Cannot push the tag. It exists locally: git push origin %s" "$tag"; exit 1; }
  df_ok "Tag %s published." "$tag"
  if command -v gh >/dev/null 2>&1; then
    (cd "$DF_DIR" && gh release create "$tag" --notes-from-tag) \
      || df_warn "GitHub release not created (gh failed): gh release create %s --notes-from-tag" "$tag"
  fi
}
