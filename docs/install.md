# dotfiles install

Install the dotfiles on a machine, or reinstall them.

## Synopsis

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/claralicious/usefull-bash-alias/master/install.sh)"
dotfiles install
```

## Description

**`install.sh`** is the bootstrap for a fresh machine. It:

1. installs the minimum: git, zsh, curl, Oh My Zsh, and Homebrew on macOS;
2. clones the repository into `~/.dotfiles` (or `$DOTFILES_DIR`) at the latest release;
3. moves your existing files (`~/.zshrc`, `~/.gitconfig`, `~/.bashrc`...) to `~/.dotfiles_backup_<date>/`;
4. runs `dotfiles install`.

**`dotfiles install`** then:

1. links `~/.zshrc` and `~/.gitconfig` to the repository;
2. creates `~/.zshrc.local` and `~/.gitconfig.local` if they are missing;
3. creates or completes the token file (same as [`dotfiles var sync`](var.md));
4. opens the module checklist (see [modules](modules.md)) and installs every enabled module;
5. offers to make zsh your login shell.

Open a new terminal afterwards.

Running `install.sh` again is safe: existing files are moved to a new `~/.dotfiles_backup_<date>/` first. If you run `dotfiles install` directly, a real file found where a link should be is renamed to `*.bak-<date>`.

## Examples

Reinstall after a broken `~/.zshrc`:

```bash
dotfiles install
```

Install somewhere else than `~/.dotfiles`:

```bash
DOTFILES_DIR=~/src/dotfiles bash -c "$(curl -fsSL https://raw.githubusercontent.com/claralicious/usefull-bash-alias/master/install.sh)"
```

Accept the preselected modules without a terminal (provisioning script, CI):

```bash
DOTFILES_ASSUME=defaults dotfiles install
```

## Files

| Path | Role |
|---|---|
| `~/.zshrc`, `~/.gitconfig` | Links into `~/.dotfiles` |
| `~/.zshrc.local`, `~/.gitconfig.local` | Your machine-specific settings, never overwritten |
| `~/.dotfiles_backup_<date>/` | Files moved aside by `install.sh` |
| `*.bak-<date>` | Files moved aside by `dotfiles install` |
| `~/.config/dotfiles/` | Module choices |

## See also

[modules](modules.md), [doctor](doctor.md), [var](var.md), [uninstall](uninstall.md)
