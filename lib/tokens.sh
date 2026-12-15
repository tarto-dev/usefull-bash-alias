# Secrets store (~/.dotfiles-tokens): `dotfiles var`. Sourced; bash 3.2 compatible.
# Line format: export KEY='value' with ' encoded as '\''. Values never appear in argv.
# A key whose modules are all off is disabled: its line stays, commented with $_DF_OFF.
_DF_OFF='# dotfiles:off '

df_mask() {
  local v=$1
  if [ "${#v}" -ge 24 ]; then printf '%s…%s' "${v:0:5}" "${v: -5}"; else df_t '(%d characters)' "${#v}"; fi
}

# df_var_get KEY: print the value (internal use). The file is ours, so sourcing is safe.
df_var_get() {
  [ -f "$DF_TOKENS" ] || return 0
  ( eval "$(sed -n "s/^$_DF_OFF\([[:blank:]]*export $1=\)/\1/p" "$DF_TOKENS")" >/dev/null 2>&1
    . "$DF_TOKENS" >/dev/null 2>&1; eval "printf '%s' \"\${$1-}\"" )
}

# _df_var_has KEY: KEY is in the file, disabled or not. _df_var_off KEY: it is there, disabled.
_df_var_has() { [ -f "$DF_TOKENS" ] && grep -Eq "^($_DF_OFF)?[[:blank:]]*export $1=" "$DF_TOKENS"; }
_df_var_off() { _df_var_has "$1" && ! grep -q "^[[:blank:]]*export $1=" "$DF_TOKENS"; }

# _df_var_elsewhere KEY: sourcing the file alone, without this environment, gives KEY a value, whatever
# the form of the line (the functions above only know "export KEY=").
_df_var_elsewhere() {
  [ -f "$DF_TOKENS" ] || return 1
  [ -n "$(env -i HOME="$HOME" PATH="$PATH" "${BASH:-bash}" --norc --noprofile -c '. "$1" >/dev/null 2>&1; printf %s "${!2}"' _ "$(df_real "$DF_TOKENS")" "$1" 2>/dev/null)" ]
}

_df_var_keys() { [ -f "$DF_TOKENS" ] && sed -En "s/^($_DF_OFF)?[[:blank:]]*export ([A-Z_][A-Z0-9_]*)=.*/\2/p" "$DF_TOKENS"; return 0; }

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

# _df_bare LINE: LINE without the disabled mark and the leading blanks, in $BARE.
_df_bare() { BARE=${1#"$_DF_OFF"}; BARE=${BARE#"${BARE%%[![:blank:]]*}"}; }

# _df_tokens_filter set|drop|off|on|append KEY [TEXT]: stdin with KEY's line given the value TEXT (added at
# the end when missing), dropped, disabled or enabled as it was; append adds TEXT after the last line.
_df_tokens_filter() {
  local op=$1 key=$2 line found= BARE
  while IFS= read -r line || [ -n "$line" ]; do
    _df_bare "$line"
    case "$BARE" in
      "export $key="*)
        found=1
        case "$op" in
          set) _df_var_line "$key" "$3" ;;
          off) printf '%s%s\n' "$_DF_OFF" "${line#"$_DF_OFF"}" ;;
          on) printf '%s\n' "${line#"$_DF_OFF"}" ;;
        esac ;;
      *) printf '%s\n' "$line" ;;
    esac
  done
  case "$op$found" in set) _df_var_line "$key" "$3" ;; append*) printf '%s\n' "$3" ;; esac
}

_df_tokens_unwritable() { df_err "Cannot write %s (disk full, permissions?): it is left as it was." "$DF_TOKENS"; return 1; }

# _df_var_rewrite OP KEY [TEXT]: the filter above applied to the token file, atomically, mode 600, through
# a symlink. On any failure the file is left as it was, an error is printed and the status is 1.
_df_var_rewrite() {
  local dest src tmp=
  dest=$(df_real "$DF_TOKENS"); src=$dest
  [ -e "$dest" ] || src=/dev/null
  tmp=$(umask 077; mktemp "$dest.XXXXXX" 2>/dev/null) || { _df_tokens_unwritable; return 1; }
  # cat does the writing: bash 3.2 does not report a failed write of its printf.
  if (set -o pipefail; _df_tokens_filter "$@" < "$src" 2>/dev/null | cat > "$tmp") && chmod 600 "$tmp" && mv -f "$tmp" "$dest"; then return 0; fi
  rm -f "$tmp"
  _df_tokens_unwritable
}

# _df_var_read [public]: value from /dev/tty (hidden unless public) or stdin when not a TTY.
_df_var_read() {
  local v=
  if [ -t 0 ]; then
    printf '%s ' "$(df_tr 'Value:')" >&2
    if [ -n "${1:-}" ]; then IFS= read -r v </dev/tty; else IFS= read -r -s v </dev/tty; printf '\n' >&2; fi
  else
    IFS= read -r v || true
  fi
  printf '%s' "$v"
}

_df_var_write() { # add|update KEY
  local mode=$1 key=$2 v
  if [ "$mode" = add ]; then
    _df_var_has "$key" && ! _df_var_off "$key" && { df_err "%s already exists. To change it: dotfiles var update %s" "$key" "$key"; exit 1; }
  else
    _df_var_has "$key" || { df_err "%s does not exist. To add it: dotfiles var add %s" "$key" "$key"; exit 1; }
  fi
  v=$(_df_var_read)
  [ -n "$v" ] || { df_err "Empty value refused. Run again: dotfiles var %s %s" "$mode" "$key"; exit 1; }
  _df_var_rewrite set "$key" "$v" || exit 1
  df_ok "%s = %s" "$key" "$(df_mask "$v")"
}

# _df_example_keys: "KEY MODULES [public]" per key of tokens.example, from the marker lines above it.
# MODULES is comma-separated, or - when the key is always wanted.
_df_example_keys() {
  awk '/^# dotfiles:public$/ { p = "public"; next }
    /^# dotfiles:modules / { m = $3; next }
    /^export / { k = $2; sub(/=.*/, "", k); print k, (m ? m : "-"), p }
    { p = m = "" }' "$DF_DIR/tokens.example" 2>/dev/null
}

# _df_mods_in MODULES IDS: one of the comma-separated MODULES is in IDS (one per line).
_df_mods_in() { printf '%s\n' "$2" | grep -qxF -f <(printf '%s\n' "$1" | tr , '\n'); }

_df_key_wanted() { [ "$1" = - ] || _df_mods_in "$1" "$(df_modules_enabled)"; } # MODULES

# _df_var_multiline KEY: the value goes on after the first line (open quote or final backslash).
_df_var_multiline() {
  local line BARE
  while IFS= read -r line || [ -n "$line" ]; do
    _df_bare "$line"
    case "$BARE" in "export $1="*\\) return 0 ;; "export $1="*) ;; *) continue ;; esac
    printf '%s\n' "$line" | "${BASH:-bash}" -n 2>/dev/null || return 0
  done < "$DF_TOKENS"
  return 1
}

# An empty line added after it would hide the value.
_df_warn_elsewhere() { df_warn "%s already has a value in %s, on a line that is not \"export %s=...\": not added." "$1" "$DF_TOKENS" "$1"; }

_df_key_disable() { # KEY
  local off=
  if _df_var_has "$1" && ! _df_var_off "$1"; then
    if _df_var_multiline "$1"; then
      df_warn "%s spans several lines in %s: left active, comment it by hand if nothing needs it." "$1" "$DF_TOKENS"
      return 0
    fi
    _df_var_rewrite off "$1" || return 1
    off=1
  fi
  if _df_var_elsewhere "$1"; then
    df_warn "%s still has a value from another line of %s: it stays active, comment that line by hand if nothing needs it." "$1" "$DF_TOKENS"
  elif [ -n "$off" ]; then df_info "%s disabled in %s: scripts outside the dotfiles no longer see it. Its value comes back with the module." "$1" "$DF_TOKENS"; fi
}

_df_key_enable() { # KEY [public]
  local v=
  if _df_var_off "$1"; then
    _df_var_rewrite on "$1" || return 1
    [ -z "$(df_var_get "$1")" ] || df_ok "%s re-enabled with its value" "$1"
  fi
  if _df_var_has "$1"; then [ -z "$(df_var_get "$1")" ] || return 0
  elif _df_var_elsewhere "$1"; then _df_warn_elsewhere "$1"; return 0; fi
  if df_is_tty && [ -z "${DOTFILES_ASSUME:-}" ]; then
    df_info "%s is needed by a module you enabled (Enter to fill it in later)." "$1"
    v=$(_df_var_read "${2:-}")
  fi
  if [ -n "$v" ] || ! _df_var_has "$1"; then _df_var_rewrite set "$1" "$v" || return 1; fi
  if [ -n "$v" ]; then df_ok "%s = %s" "$1" "$(df_mask "$v")"; else df_warn "%s: empty (dotfiles var update %s)" "$1" "$1"; fi
}

# df_tokens_follow OFF_IDS ON_IDS: modules just disabled and enabled (one per line). Keys only the
# former used are disabled, keys of the latter are restored or asked for; the others are not touched.
df_tokens_follow() {
  local key mods public
  while read -r key mods public <&3; do
    if _df_mods_in "$mods" "$2"; then _df_key_enable "$key" "$public"
    elif _df_mods_in "$mods" "$1" && ! _df_key_wanted "$mods"; then _df_key_disable "$key"; fi
  done 3<<EOF
$(_df_example_keys)
EOF
}

_df_var_list() {
  local k v
  for k in $(_df_var_keys); do
    if _df_var_off "$k"; then printf '%s  %s\n' "$k" "$(df_tr '(disabled)')"; continue; fi
    v=$(df_var_get "$k")
    if [ -n "$v" ]; then printf '%s  %s\n' "$k" "$(df_mask "$v")"; else printf '%s  %s\n' "$k" "$(df_tr '(empty)')"; fi
  done
}

_df_var_sync() {
  local ex="$DF_DIR/tokens.example" line key buf= k v leak=0 public
  [ -f "$ex" ] || { df_err "Template not found: %s. Check DOTFILES_DIR." "$ex"; exit 1; }
  if [ ! -f "$DF_TOKENS" ]; then ( umask 077; : > "$DF_TOKENS" ) 2>/dev/null || { _df_tokens_unwritable; exit 1; }; df_ok "Created: %s" "$DF_TOKENS"; fi
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      "#"*) buf="$buf$line
" ;;
      "export "*)
        key=${line#export }; key=${key%%=*}
        if ! _df_var_has "$key" && _df_key_wanted "$(_df_example_keys | sed -n "s/^$key \([^ ]*\).*/\1/p")"; then
          if _df_var_elsewhere "$key"; then _df_warn_elsewhere "$key"
          else _df_var_rewrite append "$key" "
$buf$line" || exit 1; df_info "Added: %s" "$key"; fi
        fi
        buf= ;;
      *) buf= ;;
    esac
  done < "$ex"
  chmod 600 "$DF_TOKENS" || { _df_tokens_unwritable; exit 1; }
  for k in $(_df_var_keys); do _df_var_off "$k" || [ -n "$(df_var_get "$k")" ] || df_warn "%s: empty (dotfiles var update %s)" "$k" "$k"; done
  public=" $(_df_example_keys | awk '$3 { printf "%s ", $1 }')"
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
          _df_var_rewrite drop "$key" || exit 1; df_ok "%s deleted" "$key" ;;
        show)
          _df_var_has "$key" || { df_err "%s does not exist in %s." "$key" "$DF_TOKENS"; exit 1; }
          df_warn "The value will be shown in clear on screen."
          df_confirm "$(df_t "Show %s?" "$key")" n || { df_info "Cancelled."; exit 1; }
          df_var_get "$key"; printf '\n' ;;
      esac ;;
    *) df_err "Unknown subcommand: var %s. Run \"dotfiles help\"." "$sub"; exit 2 ;;
  esac
}
