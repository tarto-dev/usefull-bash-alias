# dotfiles fix

Install every enabled module that is missing, without asking.

## Synopsis

```bash
dotfiles fix
```

## Description

`fix` is [`doctor`](doctor.md) answering yes to everything: it installs each enabled module that is not installed yet, with your package manager. A module that fails does not stop the others; the failures are counted in the exit status.

Tools without a package for your system print their manual install link, as in `doctor`.

## Examples

```console
$ dotfiles fix
Installation de yazi...
Installation de atuin...
```

```console
$ dotfiles fix
✓ Rien à réparer : tous les modules activés sont installés.
```

After installing Homebrew on Linux:

```bash
echo 'eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"' >> ~/.zshrc.local
exec zsh
dotfiles fix
```

## Exit status

`0` when nothing was missing or every install succeeded, otherwise the number of modules that failed.

## See also

[doctor](doctor.md), [modules](modules.md)
