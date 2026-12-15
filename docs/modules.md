# dotfiles modules

Choose which plugins, aliases, functions and tools are active, and install them.

## Synopsis

```bash
dotfiles modules
```

## Description

Opens the module checklist:

- with **fzf 0.45 or newer**, a list to tick: `Tab` ticks or unticks, `Enter` confirms, `Esc` cancels;
- otherwise, one yes/no question per module:

  ```console
  Activer tool:yazi (Explorateur de fichiers en terminal) ? [o/N]
  ```

The preselection follows your current choices. Modules you have never seen are preselected according to their default.

After the checklist, every enabled module that is still missing gets installed, whether you just ticked it or enabled it earlier. A tool skipped on an earlier run (for example before Homebrew was set up) is retried.

Without a terminal nothing changes, unless `DOTFILES_ASSUME=defaults` accepts the preselection:

```console
$ dotfiles modules < /dev/null
⚠ Pas de terminal : modules inchangés (DOTFILES_ASSUME=defaults pour accepter la présélection).
```

When a release adds modules, [`dotfiles update`](update.md) offers only those, once, without touching your previous choices.

## Module types

| Type | Example | What happens |
|---|---|---|
| `omz` | `omz:git` | Oh My Zsh plugin, enabled in `~/.zshrc` |
| `omz-ext` | `omz-ext:zsh-autosuggestions` | Plugin cloned into `$ZSH_CUSTOM/plugins` |
| `source` | `source:aliases-git` | File of this repository sourced by `~/.zshrc` |
| `tool` | `tool:fzf` | Package installed with brew, apt, dnf or pacman |
| `script` | `script:p10k` | Custom installer from `lib/installers.sh` |

The catalog is [`modules.conf`](../modules.conf), one module per line: `id|type|target|default|os|description`. For tools, the target lists the package per manager (`brew=git-delta apt=...`) and an optional `hint=` URL for manual installs. `os` limits a module to `macos`, `linux` or `wsl`.

## Package managers

The first one found wins, in this order: `brew`, `apt-get`, `dnf`, `pacman`. With Homebrew installed on Linux, tools come from brew. A tool without a package for your manager prints its manual install link.

## Files

| Path | Content |
|---|---|
| `~/.config/dotfiles/modules.enabled` | Enabled modules, one per line |
| `~/.config/dotfiles/modules.known` | Modules already offered to you |

## Environment

`DOTFILES_ASSUME=defaults` accepts the preselection, `DOTFILES_ASSUME=no` declines everything.

## See also

[doctor](doctor.md), [fix](fix.md), [install](install.md)
