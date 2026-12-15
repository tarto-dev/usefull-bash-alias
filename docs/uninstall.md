# dotfiles uninstall

Remove the dotfiles and give you back your previous files.

## Synopsis

```bash
dotfiles uninstall
```

## Description

The command first summarises what it will do, then asks for confirmation (default: no).

**Links.** `~/.zshrc` and `~/.gitconfig` are removed only if they are links into `~/.dotfiles`. Any other file is left in place and reported.

**Restore.** For each removed link, your previous file comes back from the latest `~/.dotfiles_backup_<date>/` that has it, or else from the latest `*.bak-<date>`. `~/.bashrc`, `~/.bash_profile`, `~/.bash_aliases` and `~/.bash_functions` are restored the same way if they are missing. An existing file is never overwritten. Backups stay where they are.

**Delete the repository (optional).** A second question (default: no) offers to delete `~/.dotfiles`, `~/.config/dotfiles` and `~/.local/state/dotfiles` (which holds the update backups). Before asking, it reports what would be lost: uncommitted changes, unpushed commits, stashes, untracked files. Your SSH aliases (`ssh/aliases.zsh`) are copied to `~/.dotfiles-ssh-aliases.zsh` first, never overwriting an existing file. Nothing is deleted if your token file or your `.local` files sit in one of those folders.

**Left for you.** Listed at the end so you can remove them by hand: `~/.dotfiles-tokens`, `~/.zshrc.local`, `~/.gitconfig.local`, `~/.dotfiles-ssh-aliases.zsh` and the backups.

Your login shell is not changed. To go back to bash: `chsh -s /bin/bash`. Then open a new terminal; without `~/.zshrc`, zsh starts its first-run assistant.

## Examples

Without a terminal, it refuses and touches nothing:

```console
$ dotfiles uninstall < /dev/null
⚠ Pas de terminal : désinstallation refusée, rien n'a été modifié. Relancez avec DOTFILES_ASSUME=yes pour confirmer sans question.
```

Scripted uninstall (answers yes to both questions, including the deletion of `~/.dotfiles`):

```bash
DOTFILES_ASSUME=yes dotfiles uninstall
```

## See also

[install](install.md)
