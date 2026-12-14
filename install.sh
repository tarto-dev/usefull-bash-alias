#!/usr/bin/env bash
# ==============================================================================
# install.sh — dotfiles bootstrap (macOS + Linux), bash 3.2 compatible
# https://github.com/claralicious/usefull-bash-alias
#
# Installs the bare minimum (Homebrew on macOS, git/zsh/curl, Oh My Zsh), clones the
# repo at its latest release, backs up existing files, then hands over to
# `dotfiles install` (module checklist, tools, tokens file).
#
#   ./install.sh            first install or reinstall
#   ./install.sh --update   same as `dotfiles update`
#
# Variables: DOTFILES_REPO_URL (clone source), DOTFILES_DIR (default ~/.dotfiles)
# ==============================================================================
set -euo pipefail

REPO_URL="${DOTFILES_REPO_URL:-https://github.com/claralicious/usefull-bash-alias.git}"
DF_DIR="${DOTFILES_DIR:-$HOME/.dotfiles}"
BACKUP_DIR="$HOME/.dotfiles_backup_$(date +%Y%m%d_%H%M%S)"
MODE="${1:-install}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
RESET='\033[0m'

info()    { echo -e "${CYAN}[info]${RESET} $*"; }
success() { echo -e "${GREEN}[ok]${RESET}   $*"; }
warn()    { echo -e "${YELLOW}[warn]${RESET} $*"; }
error()   { echo -e "${RED}[error]${RESET} $*" >&2; }

OS="$(uname)"

# sudo only when needed and available (containers run as root without sudo).
as_root() {
  if [ "$(id -u)" -eq 0 ] || ! command -v sudo >/dev/null 2>&1; then "$@"; else sudo "$@"; fi
}

install_pkg() {
  if [ "$OS" = "Darwin" ]; then
    brew install "$@"
  elif command -v apt-get >/dev/null 2>&1; then
    as_root apt-get update -q && as_root apt-get install -y "$@"
  elif command -v dnf >/dev/null 2>&1; then
    as_root dnf install -y "$@"
  elif command -v pacman >/dev/null 2>&1; then
    as_root pacman -S --noconfirm "$@"
  else
    error "No package manager found: install manually: $*"
    return 1
  fi
}

install_homebrew() {
  [ "$OS" = "Darwin" ] || return 0
  if command -v brew >/dev/null 2>&1; then success "Homebrew already installed"; return 0; fi
  info "Installing Homebrew..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  # Apple Silicon / Linuxbrew prefixes are not on PATH yet in this process.
  for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [ -x "$b" ]; then eval "$("$b" shellenv)"; break; fi
  done
}

install_base_packages() {
  local missing="" p
  for p in git zsh curl; do command -v "$p" >/dev/null 2>&1 || missing="$missing $p"; done
  if [ -z "$missing" ]; then success "git, zsh, curl already installed"; return 0; fi
  info "Installing:$missing"
  # shellcheck disable=SC2086
  install_pkg $missing
}

install_ohmyzsh() {
  if [ -d "$HOME/.oh-my-zsh" ]; then success "Oh My Zsh already installed"; return 0; fi
  info "Installing Oh My Zsh..."
  # KEEP_ZSHRC: do not touch ~/.zshrc (it gets linked later); RUNZSH/CHSH: stay in this script.
  RUNZSH=no CHSH=no KEEP_ZSHRC=yes \
    sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended
}

# Clone (or reuse) the repo, then move to the latest release tag when there is one: a fresh
# clone is reset to it (master tip may hold unreleased commits), an existing clone only
# fast-forwards. With no release tag yet, the checkout stays on the default branch tip.
setup_dotfiles_repo() {
  local tag cloned=
  if [ -d "$DF_DIR/.git" ]; then
    info "Dotfiles repo already cloned at $DF_DIR"
    git -C "$DF_DIR" fetch --tags --quiet || warn "git fetch failed: staying on the local checkout"
  else
    info "Cloning dotfiles repo to $DF_DIR..."
    git clone "$REPO_URL" "$DF_DIR"
    cloned=1
  fi
  tag="$("$DF_DIR/bin/dotfiles" _latest-tag 2>/dev/null || true)"
  if [ -z "$tag" ]; then
    info "No release tag yet: staying on the default branch"
    return 0
  fi
  if [ -n "$cloned" ]; then
    # Branch stays attached, now pointing at the release.
    git -C "$DF_DIR" reset --hard --quiet "refs/tags/$tag"
  elif ! git -C "$DF_DIR" merge --ff-only --quiet "refs/tags/$tag"; then
    warn "Cannot fast-forward to $tag (local commits or dirty tree?): staying where we are"
    return 0
  fi
  if [ "$(git -C "$DF_DIR" rev-parse HEAD)" = "$(git -C "$DF_DIR" rev-parse "refs/tags/$tag^{commit}")" ]; then
    success "Dotfiles at release $tag"
  else
    info "Dotfiles ahead of release $tag: staying on the local checkout"
  fi
}

# Back up real files (not symlinks already pointing to the dotfiles) that the install replaces.
backup_existing() {
  local targets=(
    "$HOME/.zshrc:$DF_DIR/zsh/.zshrc"
    "$HOME/.gitconfig:$DF_DIR/git/.gitconfig"
    "$HOME/.bash_aliases:"
    "$HOME/.bash_functions:"
    "$HOME/.bash_profile:"
    "$HOME/.bashrc:"
  )
  local backed_up=false entry file expected_target current_target

  for entry in "${targets[@]}"; do
    file="${entry%%:*}"
    expected_target="${entry##*:}"

    [ -e "$file" ] || [ -L "$file" ] || continue

    if [ -L "$file" ]; then
      current_target="$(readlink "$file")"
      if [ -n "$expected_target" ] && [ "$current_target" = "$expected_target" ]; then
        success "$file already linked to dotfiles, skipping"
        continue
      fi
    fi

    if [ "$backed_up" = false ]; then
      mkdir -p "$BACKUP_DIR"
      backed_up=true
      warn "Backing up existing files to $BACKUP_DIR"
    fi
    mv "$file" "$BACKUP_DIR/$(basename "$file")"
    success "Backed up $file → $BACKUP_DIR/"
  done

  if [ "$backed_up" = true ]; then
    info "Backup complete. To restore: cp $BACKUP_DIR/* ~/"
  fi
}

main() {
  if [ "$MODE" = "--update" ]; then
    [ -x "$DF_DIR/bin/dotfiles" ] || { error "Dotfiles not found at $DF_DIR: run ./install.sh first"; exit 1; }
    exec "$DF_DIR/bin/dotfiles" update
  fi

  echo ""
  echo -e "${CYAN}╔══════════════════════════════════════╗${RESET}"
  echo -e "${CYAN}║        dotfiles installer            ║${RESET}"
  echo -e "${CYAN}╚══════════════════════════════════════╝${RESET}"
  echo ""

  install_homebrew
  install_base_packages
  install_ohmyzsh
  setup_dotfiles_repo
  backup_existing
  exec "$DF_DIR/bin/dotfiles" install
}

main
