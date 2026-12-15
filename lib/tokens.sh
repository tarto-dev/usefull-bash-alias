# Secrets store (~/.dotfiles-tokens): `dotfiles var`. Sourced; bash 3.2 compatible.
# Line format: export KEY='value' with ' encoded as '\''. Values never appear in argv.

df_mask() {
  local v=$1
  if [ "${#v}" -ge 24 ]; then printf '%s…%s' "${v:0:5}" "${v: -5}"; else df_t '(%d characters)' "${#v}"; fi
}

# df_var_get KEY: print the value (internal use). The file is ours, so sourcing is safe.
df_var_get() {
  [ -f "$DF_TOKENS" ] || return 0
  ( . "$DF_TOKENS" >/dev/null 2>&1; eval "printf '%s' \"\${$1-}\"" )
}

_df_var_has() { [ -f "$DF_TOKENS" ] && grep -q "^export $1=" "$DF_TOKENS"; }

_df_var_keys() { [ -f "$DF_TOKENS" ] && sed -n "s/^export \([A-Z_][A-Z0-9_]*\)=.*/\1/p" "$DF_TOKENS"; return 0; }

_df_var_check_key() {
  case "$1" in
    ''|[!A-Z_]*|*[!A-Z0-9_]*) df_err "Invalid key: \"%s\". Expected format: %s (e.g. MANTIS_TOKEN)." "$1" '^[A-Z_][A-Z0-9_]*$'; exit 2 ;;
  esac
}

# _df_var_line KEY VALUE: the export line for KEY.
_df_var_line() {
  local q="'" esc="'\\''" v=$2
  v=${v//"$q"/$esc}
  printf "export %s='%s'\n" "$1" "$v"
}

# _df_var_rewrite KEY [VALUE]: replace KEY's line (VALUE given) or drop it (no VALUE), atomically, mode 600.
_df_var_rewrite() {
  local key=$1 tmp line
  tmp=$(umask 077; mktemp "$DF_TOKENS.XXXXXX") || { df_err "Cannot create a temporary file next to %s." "$DF_TOKENS"; exit 1; }
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      "export $key="*) [ $# -ge 2 ] && _df_var_line "$key" "$2" ;;
      *) printf '%s\n' "$line" ;;
    esac
  done < "$DF_TOKENS" > "$tmp"
  chmod 600 "$tmp" && mv "$tmp" "$DF_TOKENS"
}

# _df_var_read: value from /dev/tty (hidden) or stdin when not a TTY.
_df_var_read() {
  local v=
  if [ -t 0 ]; then
    printf '%s ' "$(df_tr 'Value:')" >&2
    IFS= read -r -s v </dev/tty; printf '\n' >&2
  else
    IFS= read -r v || true
  fi
  printf '%s' "$v"
}

_df_var_write() { # add|update KEY
  local mode=$1 key=$2 v
  if [ "$mode" = add ]; then
    _df_var_has "$key" && { df_err "%s already exists. To change it: dotfiles var update %s" "$key" "$key"; exit 1; }
  else
    _df_var_has "$key" || { df_err "%s does not exist. To add it: dotfiles var add %s" "$key" "$key"; exit 1; }
  fi
  v=$(_df_var_read)
  [ -n "$v" ] || { df_err "Empty value refused. Run again: dotfiles var %s %s" "$mode" "$key"; exit 1; }
  if [ "$mode" = add ]; then
    ( umask 077; df_ensure_eol "$DF_TOKENS"; _df_var_line "$key" "$v" >> "$DF_TOKENS" ); chmod 600 "$DF_TOKENS"
  else
    _df_var_rewrite "$key" "$v"
  fi
  df_ok "%s = %s" "$key" "$(df_mask "$v")"
}

_df_var_list() {
  local k v
  for k in $(_df_var_keys); do
    v=$(df_var_get "$k")
    if [ -n "$v" ]; then printf '%s  %s\n' "$k" "$(df_mask "$v")"; else printf '%s  (vide)\n' "$k"; fi
  done
}

_df_var_sync() {
  local ex="$DF_DIR/tokens.example" line key buf= k v leak=0 pub= public=' '
  [ -f "$ex" ] || { df_err "Template not found: %s. Check DOTFILES_DIR." "$ex"; exit 1; }
  if [ ! -f "$DF_TOKENS" ]; then ( umask 077; : > "$DF_TOKENS" ); df_ok "Created: %s" "$DF_TOKENS"; fi
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      "# dotfiles:public") pub=1; buf="$buf$line
" ;;
      "#"*) pub=; buf="$buf$line
" ;;
      "export "*)
        key=${line#export }; key=${key%%=*}
        [ -z "$pub" ] || public="$public$key "; pub=
        if ! _df_var_has "$key"; then
          ( umask 077; printf '\n%s%s\n' "$buf" "$line" >> "$DF_TOKENS" ); df_info "Added: %s" "$key"
        fi
        buf= ;;
      *) pub=; buf= ;;
    esac
  done < "$ex"
  chmod 600 "$DF_TOKENS"
  for k in $(_df_var_keys); do [ -n "$(df_var_get "$k")" ] || df_warn "%s: empty (dotfiles var update %s)" "$k" "$k"; done
  for k in $(_df_var_keys); do
    case "$public" in *" $k "*) continue ;; esac # marked « # dotfiles:public » in tokens.example
    v=$(df_var_get "$k")
    # Under 12 chars a value matches unrelated text too easily to prove a leak.
    [ "${#v}" -ge 12 ] || continue
    # Patterns come from a file descriptor, never from argv.
    if git -C "$DF_DIR" grep -F -q -f <(printf '%s\n' "$v") >/dev/null 2>&1 \
       || git -C "$DF_DIR" log --all -p 2>/dev/null | grep -F -q -f <(printf '%s\n' "$v"); then
      df_warn "%s: value found in the repository (compromised: revoke it)" "$k"; leak=1
    fi
  done
  [ "$leak" -eq 0 ] || exit 3
  df_ok "Token file up to date."
}

df_cmd_var() {
  local sub=${1:-list} key=${2:-}
  [ $# -gt 0 ] && shift
  case "$sub" in
    list) _df_var_list ;;
    sync) _df_var_sync ;;
    add|update|delete|show)
      _df_var_check_key "$key"
      case "$sub" in
        add|update) _df_var_write "$sub" "$key" ;;
        delete)
          _df_var_has "$key" || { df_err "%s does not exist in %s." "$key" "$DF_TOKENS"; exit 1; }
          df_confirm "$(df_t "Delete %s?" "$key")" n || { df_info "Cancelled (nothing deleted). In a script: DOTFILES_ASSUME=yes."; exit 1; }
          _df_var_rewrite "$key"; df_ok "%s deleted" "$key" ;;
        show)
          _df_var_has "$key" || { df_err "%s does not exist in %s." "$key" "$DF_TOKENS"; exit 1; }
          df_warn "The value will be shown in clear on screen."
          df_confirm "$(df_t "Show %s?" "$key")" n || { df_info "Cancelled."; exit 1; }
          df_var_get "$key"; printf '\n' ;;
      esac ;;
    *) df_err "Unknown subcommand: var %s. Run \"dotfiles help\"." "$sub"; exit 2 ;;
  esac
}
