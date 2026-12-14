# dotfiles doctor

Check that every enabled module is installed, and offer to install what is missing, one module at a time.

## Synopsis

```bash
dotfiles doctor
dotfiles check
```

`check` and `doctor` are the same command.

## Description

For each enabled module that installs something (tools, installer scripts, external Oh My Zsh plugins), `doctor` prints `✓ <module> installé` or `⚠ <module> manquant` with the manual install link when there is one.

If something is missing, it asks once for the whole list, then once per module:

<img src="img/doctor.svg" alt="dotfiles doctor finding two missing tools and asking about each one" width="760">

Answer `n` to skip a module; it stays enabled and `doctor` will report it again next time. To install everything without questions, use [`dotfiles fix`](fix.md).

### "pas de paquet pour ce système"

The tool has no package for your package manager. Install it by hand from the link, or install Homebrew (see [Platform notes](../README.md#platform-notes)).

### "brew est installé mais pas chargé dans ce shell"

Homebrew exists on disk but your current shell was opened before it was added to the PATH. Reload, then run `doctor` again:

```bash
exec zsh
```

If it still happens in a new terminal, add `eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"` (or your brew path) to `~/.zshrc.local`.

## Examples

Everything in place:

```console
$ dotfiles doctor
✓ omz-ext:zsh-autosuggestions installé
✓ tool:fzf installé
✓ script:p10k installé
```

In a script, without questions (only reports):

```bash
dotfiles doctor < /dev/null || echo "something is missing"
```

## Exit status

`0` when everything is installed (including after installing the missing modules), `1` when something is still missing.

## See also

[fix](fix.md), [modules](modules.md)
