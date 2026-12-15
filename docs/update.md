# dotfiles update

Update to the latest release, with a backup and automatic rollback.

## Synopsis

```bash
dotfiles update [--yes]
```

## Description

Updates follow releases (`vX.Y.Z` tags), never the raw commits on `master`.

**In the background.** Once a day, a silent `git fetch` looks for a new release. At the next prompt you see the changelog and one question:

```console
New dotfiles version: v1.2.0 → v1.3.0
...changelog...
Update now? [y/N/l=later]
```

`y` updates, `N` declines, `l` (later) stays quiet for 24 hours. In French the prompt reads `[o/N/p=plus tard]`; both letter sets are accepted.

**On demand.** `dotfiles update` fetches right away and asks the same question. `--yes` skips the question, which is required without a terminal.

Each update:

1. refuses to start, and changes nothing, if `~/.dotfiles` has uncommitted changes, a detached HEAD or unpushed commits;
2. writes a backup to `~/.local/state/dotfiles/backups/<date>/`: current commit, `~/.config/dotfiles`, the token file, `~/.zshrc` and `~/.gitconfig` (the last 5 backups are kept);
3. merges the release, relinks, completes the token file, and offers the modules new in this release;
4. rolls back on its own if anything fails.

`dotfiles update` only follows releases. On a machine where you develop the dotfiles, get unreleased commits with `git -C ~/.dotfiles pull`.

## Examples

```console
$ dotfiles update
✓ Already up to date (v1.3.0).
```

```console
$ dotfiles update --yes
✓ Dotfiles updated: v1.3.0 (backup: /home/you/.local/state/dotfiles/backups/20261215-093000).
```

When `~/.dotfiles` has local changes:

```console
$ dotfiles update
✗ The repository /home/you/.dotfiles has uncommitted changes:
   M zsh/.zshrc
✗ Commit or stash them, then run again. Nothing changed.
```

## Exit status

`0` up to date or updated, `1` refused or failed (nothing changed, or rolled back), `2` unknown option.

## Files

`~/.local/state/dotfiles/backups/` holds the backups. `~/.local/state/dotfiles/` also stores when the last check ran and the "later" delay.

## See also

[rollback](rollback.md), [release](release.md), [modules](modules.md)
