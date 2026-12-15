# Module loader: turns modules.conf + modules.enabled into arrays that .zshrc consumes.
# Needs DF_DIR and DF_CONFIG. Pure zsh, no subprocess except the one-time legacy fallback.
typeset -ga plugins _df_sources _df_inits
typeset -g _df_theme

# _df_real_tty FD (0 or 1): FD is a terminal, also while p10k instant prompt has parked the real
# fds in __p9k_fd_0/__p9k_fd_1 (it points 0 at /dev/null and 1 at a file until the first prompt).
_df_real_tty() {
  [[ -t $1 ]] && return 0
  local saved=__p9k_fd_$1
  [[ -n ${(P)saved} && -t ${(P)saved} ]]
}

_df_load_plan() {
  local file=$DF_CONFIG/modules.enabled id type target rest
  local -A enabled
  local -a ids
  local hl=0

  if [[ -f $file ]]; then
    ids=("${(@f)$(<$file)}")
  else
    # Before the first `dotfiles modules` run: keep what the pre-manifest install loaded.
    ids=("${(@f)$("$DF_DIR/bin/dotfiles" _legacy-ids 2>/dev/null)}")
  fi
  for id in $ids; do
    [[ $id == source:mantis-release ]] && id=source:mantis # renamed, see _df_ids in lib/modules.sh
    [[ -n $id ]] && enabled[$id]=1
  done

  plugins=() _df_sources=() _df_inits=() _df_theme=
  [[ -r $DF_DIR/modules.conf ]] || return 0
  while IFS='|' read -r id type target rest; do
    [[ -z $id || $id == \#* ]] && continue
    (( ${+enabled[$id]} )) || continue
    case $type in
      omz) plugins+=($target) ;;
      omz-ext)
        # URL basename is the plugin name; highlighting must be loaded last.
        if [[ ${target:t} == zsh-syntax-highlighting ]]; then hl=1; else plugins+=(${target:t}); fi ;;
      source) _df_sources+=($target) ;;
      tool|script)
        [[ $id == script:p10k ]] && _df_theme=powerlevel10k/powerlevel10k
        [[ -f $DF_DIR/zsh/init/${id#*:}.zsh ]] && _df_inits+=($DF_DIR/zsh/init/${id#*:}.zsh) ;;
    esac
  done < $DF_DIR/modules.conf
  (( hl )) && plugins+=(zsh-syntax-highlighting)
  return 0
}
