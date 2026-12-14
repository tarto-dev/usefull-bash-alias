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

df_info() { printf '%s\n' "$*"; }
df_ok()   { printf '✓ %s\n' "$*"; }
df_warn() { printf '⚠ %s\n' "$*" >&2; }
df_err()  { printf '✗ %s\n' "$*" >&2; }

df_is_tty() { [ -t 0 ] && [ -t 1 ]; }

# df_ensure_eol FILE: before an append, end a non-empty FILE with a newline (hand edits may lack one).
df_ensure_eol() { if [ -s "$1" ] && [ -n "$(tail -c 1 "$1")" ]; then printf '\n' >> "$1"; fi; }

# df_confirm QUESTION [y|n]: 0 = yes. Never reads without a TTY.
df_confirm() {
  local q=$1 def=${2:-n} hint ans
  case "${DOTFILES_ASSUME:-}" in yes) return 0 ;; no) return 1 ;; esac
  df_is_tty || return 1
  if [ "$def" = y ]; then hint='[O/n]'; else hint='[o/N]'; fi
  printf '%s %s ' "$q" "$hint" >&2
  read -r ans </dev/tty || return 1
  case "${ans:-$def}" in y|Y|o|O|yes|oui) return 0 ;; *) return 1 ;; esac
}
