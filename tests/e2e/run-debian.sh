#!/usr/bin/env bash
# End-to-end first install in a Debian container (non-root user, repo mounted read-only).
# Needs Docker; the container never touches the host $HOME.
set -u
here=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$(dirname "$here")")
img=dotfiles-e2e-debian
docker build -q -t "$img" -f "$here/Dockerfile.debian" "$here" >/dev/null || { echo "docker build failed" >&2; exit 2; }

# Test the committed HEAD from a standalone clone (a worktree's .git is a pointer file that
# does not resolve inside the container).
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
git clone -q --no-hardlinks "$root" "$tmp/repo" || exit 2

docker run --rm -v "$tmp/repo:/repo:ro" "$img" bash -c '
set -u
fail=0
ok() { echo "ok   $1"; }
ko() { echo "FAIL $1" >&2; fail=1; }
git config --global --add safe.directory /repo
export DOTFILES_REPO_URL=file:///repo DOTFILES_ASSUME=defaults
# The mounted install.sh runs; it clones /repo to ~/.dotfiles.
bash /repo/install.sh || ko "install.sh exit status"

[ -L ~/.zshrc ] && ok "zshrc symlink" || ko "zshrc symlink"
mode=$(stat -c %a ~/.dotfiles-tokens 2>/dev/null); [ "$mode" = 600 ] && ok "tokens mode 600" || ko "tokens mode ($mode)"
en=~/.config/dotfiles/modules.enabled
[ -s "$en" ] && ok "modules.enabled not empty" || ko "modules.enabled empty"
grep -qx "source:aliases-macos" "$en" && ko "aliases-macos enabled on Linux" || ok "no aliases-macos"
zsh -i -c "type dotfiles" </dev/null >/dev/null 2>&1 && ok "dotfiles available in zsh" || ko "dotfiles not found in zsh -i"
out=$(zsh -c exit 2>&1); [ -z "$out" ] && ok "zsh -c exit silent" || ko "zsh -c exit printed: $out"
exit $fail
'
