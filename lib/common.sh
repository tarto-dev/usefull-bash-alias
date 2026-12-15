# Common helpers for the dotfiles CLI. Sourced; bash 3.2 compatible.

DF_DIR=${DOTFILES_DIR:-$HOME/.dotfiles}
DF_CONFIG=${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles
DF_STATE=${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles
DF_TOKENS=${DOTFILES_TOKENS_FILE:-$HOME/.dotfiles-tokens}

df_os() {
  case "${DOTFILES_UNAME:-$(uname)}" in
    Darwin) echo macos ;;
    *)
      if grep -qi microsoft "${DOTFILES_PROC_VERSION:-/proc/version}" 2>/dev/null; then echo wsl; else echo linux; fi ;;
  esac
}

df_pkg_manager() {
  local m
  for m in brew:brew apt-get:apt dnf:dnf pacman:pacman; do
    if command -v "${m%%:*}" >/dev/null 2>&1; then echo "${m##*:}"; return 0; fi
  done
  echo none
}

# df_semver_gt A B: status 0 iff A > B (X.Y.Z, optional leading v).
df_semver_gt() {
  local a=${1#v} b=${2#v} i x y
  for i in 1 2 3; do
    x=${a%%.*}; y=${b%%.*}
    case "$a" in *.*) a=${a#*.} ;; *) a=0 ;; esac
    case "$b" in *.*) b=${b#*.} ;; *) b=0 ;; esac
    x=$((10#${x:-0})); y=$((10#${y:-0}))
    [ "$x" -gt "$y" ] && return 0
    [ "$x" -lt "$y" ] && return 1
  done
  return 1
}

# Messages are English printf formats; lib/i18n/<lang>.tsv maps them (english<TAB>translation).
# Language: DOTFILES_LANG, else the locale (LC_ALL, LC_MESSAGES, LANG): fr* gives French, anything else English.
DF_I18N=${DF_I18N:-$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/i18n}
df_lang() { case "${DOTFILES_LANG:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}" in fr*) echo fr ;; *) echo en ;; esac; }
DF_LANG=$(df_lang)

# df_tr MSGID: MSGID translated to DF_LANG, or MSGID itself when there is no translation.
df_tr() {
  local t
  if [ "$DF_LANG" != en ] && [ -f "$DF_I18N/$DF_LANG.tsv" ] \
    && t=$(DF_K=$1 awk -F'\t' '$1 == ENVIRON["DF_K"] { print $2; f = 1; exit } END { exit !f }' "$DF_I18N/$DF_LANG.tsv"); then
    printf '%s' "$t"
  else
    printf '%s' "$1"
  fi
}

# df_t FMT [ARGS...]: printf of the translated FMT (no trailing newline). Keep values in ARGS, never in FMT.
df_t() { local f; f=$(df_tr "$1"); shift; # shellcheck disable=SC2059
  printf -- "$f" "$@"; }

# Internal command for the zsh side (ext/dotfiles.zsh): prints MSGID translated.
df_cmd__tr() { df_tr "$1"; printf '\n'; }

df_info() { printf '%s\n' "$(df_t "$@")"; }
df_ok()   { printf '✓ %s\n' "$(df_t "$@")"; }
df_warn() { printf '⚠ %s\n' "$(df_t "$@")" >&2; }
df_err()  { printf '✗ %s\n' "$(df_t "$@")" >&2; }

df_is_tty() { [ -t 0 ] && [ -t 1 ]; }

# df_ensure_eol FILE: before an append, end a non-empty FILE with a newline (hand edits may lack one).
df_ensure_eol() { if [ -s "$1" ] && [ -n "$(tail -c 1 "$1")" ]; then printf '\n' >> "$1"; fi; }

# df_real PATH: physical path of PATH, symlinks followed (PATH itself may not exist).
df_real() {
  local p=$1 t n=0
  while [ -L "$p" ] && [ "$n" -lt 40 ]; do
    t=$(readlink "$p"); n=$((n + 1))
    case "$t" in /*) p=$t ;; *) p=$(dirname "$p")/$t ;; esac
  done
  if [ -d "$p" ]; then (cd -P "$p" 2>/dev/null && pwd)
  else t=$(cd -P "$(dirname "$p")" 2>/dev/null && pwd) && printf '%s/%s\n' "${t%/}" "$(basename "$p")"; fi
}

# df_confirm QUESTION [y|n]: 0 = yes. Never reads without a TTY. QUESTION is already translated (df_t).
df_confirm() {
  local q=$1 def=${2:-n} hint ans
  case "${DOTFILES_ASSUME:-}" in yes) return 0 ;; no) return 1 ;; esac
  df_is_tty || return 1
  if [ "$def" = y ]; then hint=$(df_tr '[Y/n]'); else hint=$(df_tr '[y/N]'); fi
  printf '%s %s ' "$q" "$hint" >&2
  read -r ans </dev/tty || return 1
  case "${ans:-$def}" in y|Y|o|O|yes|oui) return 0 ;; *) return 1 ;; esac
}
