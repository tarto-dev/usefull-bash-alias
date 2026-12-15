# Installers for the dotfiles modules. Sourced after common.sh; bash 3.2 compatible.

# Run a command with sudo only when needed and available.
df_sudo() {
  if [ "$(id -u)" -eq 0 ] || ! command -v sudo >/dev/null 2>&1; then "$@"; else sudo "$@"; fi
}

# apt package lists may be empty on a fresh machine: refresh once per process, before the first install.
_df_apt_install() {
  if [ -z "${_DF_APT_UPDATED:-}" ]; then df_sudo apt-get update -q || return 1; _DF_APT_UPDATED=1; fi
  df_sudo apt-get install -y "$@"
}

# df_pkg_install PKG...: install with the detected package manager.
df_pkg_install() {
  case "$(df_pkg_manager)" in
    brew) brew install "$@" ;;
    apt) _df_apt_install "$@" ;;
    dnf) df_sudo dnf install -y "$@" ;;
    pacman) df_sudo pacman -S --noconfirm "$@" ;;
    *) df_warn "No package manager found: install by hand: %s" "$*"; return 1 ;;
  esac
}

df_install_p10k() {
  local dir="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/themes/powerlevel10k"
  if [ -d "$dir" ]; then df_ok "%s already installed" Powerlevel10k; return 0; fi
  df_info "Installing %s..." Powerlevel10k
  git clone --depth=1 https://github.com/romkatv/powerlevel10k.git "$dir"
}

# bat is called "batcat" on Debian/Ubuntu: symlink it as "bat".
df_install_bat() {
  if command -v bat >/dev/null 2>&1; then df_ok "%s already installed" bat; return 0; fi
  if [ "$(df_pkg_manager)" = apt ]; then
    _df_apt_install bat 2>/dev/null || _df_apt_install batcat || return 1
    if command -v batcat >/dev/null 2>&1 && ! command -v bat >/dev/null 2>&1; then
      mkdir -p "$HOME/.local/bin"
      ln -sf "$(command -v batcat)" "$HOME/.local/bin/bat"
      df_ok "bat linked from batcat to ~/.local/bin/bat"
    fi
    return 0
  fi
  df_pkg_install bat
}

# eza is not in the standard apt repos: deb repo first, then GitHub release binary.
df_install_eza() {
  if command -v eza >/dev/null 2>&1; then df_ok "%s already installed" eza; return 0; fi
  if [ "$(df_os)" = macos ]; then brew install eza; return; fi
  case "$(df_pkg_manager)" in dnf|pacman) df_pkg_install eza && return 0 ;; esac
  if [ "$(df_pkg_manager)" = apt ]; then
    df_info "Installing eza from its deb repository..."
    df_sudo mkdir -p /etc/apt/keyrings
    # Without gpg the key cannot be installed: skip the repo (a keyless source would break every apt update).
    if command -v gpg >/dev/null 2>&1 \
      && curl -fsSL https://raw.githubusercontent.com/eza-community/eza/main/deb.asc \
        | df_sudo gpg --dearmor -o /etc/apt/keyrings/gierens.gpg 2>/dev/null; then
      echo "deb [signed-by=/etc/apt/keyrings/gierens.gpg] http://deb.gierens.de stable main" \
        | df_sudo tee /etc/apt/sources.list.d/gierens.list >/dev/null
      df_sudo chmod 644 /etc/apt/keyrings/gierens.gpg /etc/apt/sources.list.d/gierens.list
      if df_sudo apt-get update -q && df_sudo apt-get install -y eza; then df_ok "%s installed" eza; return 0; fi
    fi
  fi
  local arch eza_arch tmpdir rc
  arch=$(uname -m)
  case "$arch" in
    x86_64) eza_arch=x86_64-unknown-linux-gnu ;;
    aarch64) eza_arch=aarch64-unknown-linux-gnu ;;
    *) df_warn "eza: architecture %s not supported, see %s" "$arch" https://github.com/eza-community/eza/releases; return 1 ;;
  esac
  tmpdir=$(mktemp -d)
  curl -fsSL -o "$tmpdir/eza.tar.gz" "https://github.com/eza-community/eza/releases/latest/download/eza_${eza_arch}.tar.gz" \
    && tar -xzf "$tmpdir/eza.tar.gz" -C "$tmpdir" \
    && df_sudo mv "$tmpdir/eza" /usr/local/bin/eza \
    && df_sudo chmod +x /usr/local/bin/eza
  rc=$?
  rm -rf "$tmpdir"
  [ "$rc" -eq 0 ] && df_ok "eza installed in /usr/local/bin/eza" || df_warn "%s: install it by hand: %s" eza https://github.com/eza-community/eza/releases
  return $rc
}

# Welcome banner: fortune, ponysay, lolcat and the Kaamelott fortunes. Best effort, returns 1 if anything failed.
df_install_welcome() {
  local rc=0 tmpdir deb=ponysay_3.0.3+20210327-1_all.deb fdir="$HOME/.local/share/fortunes-kaamelott"
  if ! command -v fortune >/dev/null 2>&1; then
    case "$(df_pkg_manager)" in
      brew) df_pkg_install fortune ;;
      *) df_pkg_install fortune-mod ;;
    esac || rc=1
  fi
  if [ "$(df_os)" = macos ]; then
    local t
    for t in ponysay lolcat; do command -v "$t" >/dev/null 2>&1 || df_pkg_install "$t" || rc=1; done
  else
    if ! command -v ponysay >/dev/null 2>&1; then
      tmpdir=$(mktemp -d)
      curl -fsSL -o "$tmpdir/$deb" "https://vcheng.org/ponysay/$deb" && df_sudo apt install -y "$tmpdir/$deb" \
        || { df_warn "%s: install it by hand: %s" ponysay "https://vcheng.org/ponysay/$deb"; rc=1; }
      rm -rf "$tmpdir"
    fi
    if ! command -v lolcat >/dev/null 2>&1; then
      if df_pkg_install lolcat >/dev/null 2>&1; then :
      elif command -v gem >/dev/null 2>&1; then gem install lolcat >/dev/null 2>&1 || { df_warn "lolcat: gem install failed"; rc=1; }
      else pip3 install lolcat >/dev/null 2>&1 || { df_warn "lolcat: try gem install lolcat"; rc=1; }
      fi
    fi
  fi
  if [ ! -d "$fdir" ]; then
    mkdir -p "$(dirname "$fdir")"
    git clone https://github.com/methatronc/fortunes-kaamelott "$fdir" || return 1
    if command -v strfile >/dev/null 2>&1; then strfile "$fdir/fortunes-kaamelott" >/dev/null 2>&1 || true
    else df_warn "strfile not found: run strfile %s" "$fdir/fortunes-kaamelott"; fi
  fi
  return $rc
}
