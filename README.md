# usefull-bash-alias

A personal zsh setup (aliases, functions, plugins and tools) driven by a single `dotfiles` command. Every piece is an opt-in module, updates follow tagged releases with automatic rollback, and secrets live outside the repository.

Works on macOS, Linux (apt, dnf, pacman, Homebrew) and WSL.

<p align="center"><img src="docs/img/welcome.svg" alt="A new terminal greets you with a pony quoting Kaamelott" width="640"></p>

> **Language:** the `dotfiles` command speaks English, or French when your locale is French. Force it with `DOTFILES_LANG=en` or `DOTFILES_LANG=fr` (in `~/.zshrc.local`). See [docs](docs/README.md#language).

## Table of contents

- [Features](#features)
- [Quick start](#quick-start)
- [The `dotfiles` command](#the-dotfiles-command)
- [Modules](#modules)
- [Shell shortcuts](#shell-shortcuts)
- [Tokens and secrets](#tokens-and-secrets)
- [Machine-specific configuration](#machine-specific-configuration)
- [Updates and rollback](#updates-and-rollback)
- [Platform notes](#platform-notes)
- [Repository layout](#repository-layout)
- [Development](#development)

## Features

- **One command for everything**: install, update, roll back, pick modules, manage tokens, check and repair the setup, uninstall. See [`dotfiles help`](docs/help.md).
- **Opt-in modules**: Oh My Zsh plugins, alias and function packs, and CLI tools (fzf, zoxide, eza, bat, delta, yazi, atuin...), each one switched on or off from a checklist.
- **Self-repair**: [`dotfiles doctor`](docs/doctor.md) lists what is missing and offers to install it, one module at a time. [`dotfiles fix`](docs/fix.md) does it without asking.
- **Safe updates**: releases only, a backup before each update, automatic rollback on failure.
- **Secrets kept out of git**: tokens live in `~/.dotfiles-tokens` (mode 600), are typed without echo, and are checked against the repository history for leaks.
- **Clean uninstall**: your previous `~/.zshrc`, `~/.gitconfig` and bash files come back.

## Quick start

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/claralicious/usefull-bash-alias/master/install.sh)"
```

The installer sets up the basics (git, zsh, curl, Oh My Zsh, plus Homebrew on macOS), clones the latest release into `~/.dotfiles`, moves your existing dotfiles to `~/.dotfiles_backup_<date>`, then lets you choose your modules. Open a new terminal when it is done.

Full details: [docs/install.md](docs/install.md).

Then check that everything is in place:

```bash
dotfiles doctor
```

## The `dotfiles` command

<img src="docs/img/help.svg" alt="dotfiles help output" width="760">

Each command has its own manual page in [`docs/`](docs/README.md):

| Command | What it does | Manual |
|---|---|---|
| `dotfiles install` | First install or reinstall: links, local files, tokens, modules, login shell | [install](docs/install.md) |
| `dotfiles update [--yes]` | Check for a new release now and offer to update | [update](docs/update.md) |
| `dotfiles rollback [BACKUP]` | Go back to the state saved before an update | [rollback](docs/rollback.md) |
| `dotfiles modules` | Reopen the module checklist and install what you enable | [modules](docs/modules.md) |
| `dotfiles doctor` / `check` | Check enabled modules, offer to install missing ones one by one | [doctor](docs/doctor.md) |
| `dotfiles fix` | Install every missing enabled module, no questions | [fix](docs/fix.md) |
| `dotfiles var ...` | List, add, update, delete, show and sync tokens | [var](docs/var.md) |
| `dotfiles release X.Y.Z` | Maintainer: tag and publish a release | [release](docs/release.md) |
| `dotfiles uninstall` | Remove the links and restore your previous files | [uninstall](docs/uninstall.md) |
| `dotfiles help` | Command list and shell shortcuts | [help](docs/help.md) |

The older names still work as aliases: `dotfiles-update`, `dotfiles-check`, `dotfiles-install-requirements` (same as `dotfiles modules`) and `dotfiles-help`.

## Modules

Every plugin, alias pack, function pack and tool is a module listed in [`modules.conf`](modules.conf). Modules limited to one system (`macos`, `linux`, `wsl`) are only offered there.

| Module | Default | What it brings |
|---|---|---|
| `omz:git` | on | Oh My Zsh git aliases and functions |
| `omz:urltools` | on | `urlencode` / `urldecode` |
| `omz:bgnotify` | on | Desktop notification when a long command ends |
| `omz-ext:zsh-autosuggestions` | on | Suggestions from your history |
| `omz-ext:zsh-syntax-highlighting` | on | Command line highlighting |
| `omz-ext:zsh-history-enquirer` | off | Interactive history search |
| `omz:docker`, `omz:docker-compose`, `omz:composer` | off | Completions and aliases |
| `omz:sudo` | off | Press Esc twice to prefix the command with `sudo` |
| `source:aliases-system`, `source:aliases-git` | on | System and git aliases |
| `source:aliases-macos` / `source:aliases-linux` | on | Platform aliases (`cpuinfo`, `meminfo`, `psmem`...) |
| `source:functions-git`, `-files`, `-network`, `-utils` | on | Shell functions, see [shortcuts](docs/shortcuts.md) |
| `source:lc-release` | off | `lc-release`: release notes from Conventional Commits |
| `source:smart-commit` | off | `smart-commit`: atomic commits written by Claude Code |
| `source:mantis` | off | Mantis tickets from the terminal: read, list, status, assign, note, see [shortcuts](docs/shortcuts.md#mantis) |
| `tool:fzf`, `tool:zoxide`, `tool:thefuck` | on | Fuzzy finder, smarter `cd`, fix the last command |
| `script:eza`, `script:bat` | on | Modern `ls` and `cat` |
| `script:welcome` | on | Greeting: fortune, ponysay, lolcat and Kaamelott quotes |
| `script:p10k` | on | Powerlevel10k prompt |
| `tool:lando` | off | Docker dev environments (manual install) |
| `tool:delta`, `tool:ast-grep`, `tool:xh`, `tool:hyperfine`, `tool:yazi`, `tool:atuin` | off | Git diffs, AST search, HTTP client, benchmarks, file manager, synced history |

Pick them with [`dotfiles modules`](docs/modules.md). New modules shipped by a release are offered once, without touching your previous choices.

## Shell shortcuts

The alias and function packs add a few dozen shortcuts. The full list, with examples, is in [docs/shortcuts.md](docs/shortcuts.md). A taste:

<img src="docs/img/lc1.svg" alt="lc1: the last ten commits, one line each" width="760">

```bash
git-nb feat/login        # create a branch and push it
git-cleaner              # delete local branches already merged
lc-release origin/release  # release notes, grouped by commit type
extract archive.tar.gz   # unpack any archive
ssl-test example.com     # certificate validity dates
genpwd 24                # random password
```

## Tokens and secrets

Secrets live in `~/.dotfiles-tokens` (mode 600, outside the repository), loaded by `~/.zshrc`. Values are typed without echo and never shown in full unless you ask.

```console
$ dotfiles var
MANTIS_URL  https…e.com
MANTIS_TOKEN  AbCdE…vWxYz
HF_TOKEN  (12 characters)
```

Keys follow their modules: enabling `source:mantis` asks for `MANTIS_URL` and `MANTIS_TOKEN`, disabling it comments them in the file without losing the values.

`dotfiles var sync` also searches the repository and its history for each value: a value found there is compromised and must be revoked. See [docs/var.md](docs/var.md).

## Machine-specific configuration

| File | Role |
|---|---|
| `~/.zshrc.local` | Loaded last by `~/.zshrc`. Machine-specific variables, aliases, PATH (for example `brew shellenv`). Never versioned or overwritten. |
| `~/.gitconfig.local` | Same for git: credential helpers, signing key... |
| `~/.gitconfig-github` (and other `~/.gitconfig-*`) | Included by `.gitconfig` depending on the remote URL. Put your `[user]` name and email there, one identity per host. |
| `~/.dotfiles/ssh/aliases.zsh` | Your SSH aliases. Ignored by git, created empty at install. |

Do not put secrets in these files: use [tokens](#tokens-and-secrets).

## Updates and rollback

Updates follow releases (`vX.Y.Z` tags), not the commits on `master`. Once a day a silent background fetch looks for a new release. At the next prompt you see the changelog and answer `y` (update), `N` (no) or `l` (later: ask again in 24 hours).

```console
$ dotfiles update
✓ Already up to date (v1.3.0).
```

Before each update a backup goes to `~/.local/state/dotfiles/backups/` (the last 5 are kept). If the update fails, it rolls back on its own. See [docs/update.md](docs/update.md) and [docs/rollback.md](docs/rollback.md).

## Platform notes

**Debian and Ubuntu.** Several tools (delta, ast-grep, xh, yazi, atuin) have no apt package on Debian 12. Install [Homebrew for Linux](https://brew.sh), load it, then repair:

```bash
echo 'eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"' >> ~/.zshrc.local
exec zsh
dotfiles fix
```

Once brew is on the PATH, the installer uses it before apt. If brew is installed but your shell was opened before, `doctor` tells you to run `exec zsh`.

**WSL** is detected automatically: the `linux` modules apply and packages go through the distribution's package manager.

**macOS** uses Homebrew, installed by `install.sh` if missing.

## Repository layout

```
.
├── install.sh              # Bootstrap installer (macOS, Linux, WSL)
├── bin/dotfiles            # The dotfiles command
├── lib/                    # Its code: modules, tokens, update, uninstall...
├── modules.conf            # Module catalog
├── tokens.example          # Template for ~/.dotfiles-tokens
├── git/.gitconfig          # Linked to ~/.gitconfig
├── zsh/.zshrc              # Linked to ~/.zshrc
├── zsh/init/               # Per-tool init (fzf, zoxide, atuin, welcome...)
├── aliases/                # system, git, macos, linux
├── functions/              # git, lc-release, files, network, utils
├── ext/                    # dotfiles.zsh, smart-commit, mantis, mantis-release, release-notes.sh
├── docs/                   # Manual pages for each command
├── tests/                  # Test suite (bash)
└── ssh/aliases.zsh         # Local SSH aliases (ignored by git)
```

## Development

Run the test suite (bash, no dependencies):

```bash
bash tests/run.sh
```

`dotfiles update` only follows releases. On a machine where you work on the dotfiles, pull unreleased commits with `git -C ~/.dotfiles pull`, and publish with [`dotfiles release`](docs/release.md).
