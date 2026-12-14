# dotfiles rollback

Go back to the state saved before an update.

## Synopsis

```bash
dotfiles rollback [BACKUP]
```

## Description

Every [`dotfiles update`](update.md) writes a backup first. `rollback` restores the latest one, or the one you name: the repository goes back to the saved commit, and `~/.config/dotfiles`, the token file, `~/.zshrc` and `~/.gitconfig` are restored.

It refuses, and changes nothing, when:

- the working tree is not clean;
- the saved commit is not an ancestor of the current one;
- commits that exist only on this machine would be lost.

Files changed since the backup are kept next to the restored ones as `*.before-rollback`.

A failed update rolls back on its own; you only need this command to undo an update that succeeded.

## Examples

```bash
dotfiles rollback                    # latest backup
dotfiles rollback 20261214-093000    # a specific backup
```

```console
$ dotfiles rollback
✓ Retour à 935edc5
```

With no backup yet:

```console
$ dotfiles rollback
✗ Aucune sauvegarde trouvée : rien à restaurer. Une sauvegarde est créée à chaque « dotfiles update ».
```

## Files

Backups: `~/.local/state/dotfiles/backups/<date>/` (the last 5 are kept).

## See also

[update](update.md)
