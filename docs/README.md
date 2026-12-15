# dotfiles manual

One page per `dotfiles` command, in the spirit of `man`. Each page has the same sections: synopsis, description, examples, files, environment, see also.

| Page | Command |
|---|---|
| [install](install.md) | `dotfiles install`, and the `install.sh` bootstrap |
| [update](update.md) | `dotfiles update [--yes]` |
| [rollback](rollback.md) | `dotfiles rollback [BACKUP]` |
| [modules](modules.md) | `dotfiles modules` |
| [doctor](doctor.md) | `dotfiles doctor`, `dotfiles check` |
| [fix](fix.md) | `dotfiles fix` |
| [var](var.md) | `dotfiles var [list\|add\|update\|delete\|show\|sync]` |
| [release](release.md) | `dotfiles release X.Y.Z` (maintainer) |
| [uninstall](uninstall.md) | `dotfiles uninstall` |
| [help](help.md) | `dotfiles help` |
| [shortcuts](shortcuts.md) | Aliases and shell functions added by the modules |

Examples show real output; lines start with `✓` (done), `⚠` (warning) or `✗` (error).

## Language

The command speaks English, or French when your locale says so (`LC_ALL`, then `LC_MESSAGES`, then `LANG` starting with `fr`). Force it with `DOTFILES_LANG`:

```bash
echo 'export DOTFILES_LANG=fr' >> ~/.zshrc.local   # or en
```

Translations live in [`lib/i18n/fr.tsv`](../lib/i18n/fr.tsv), one `english<TAB>translation` line per message. A message without a translation is shown in English. To add a language, add `lib/i18n/<lang>.tsv` and its detection in `df_lang` (`lib/common.sh`).

## Environment variables used by every command

| Variable | Default | Effect |
|---|---|---|
| `DOTFILES_DIR` | `~/.dotfiles` | Where the repository lives |
| `DOTFILES_LANG` | from the locale | `en` or `fr`, see [Language](#language) |
| `DOTFILES_ASSUME` | unset | Answer prompts without a terminal: `yes`, `no`, or `defaults` (module checklist only) |
| `DOTFILES_TOKENS_FILE` | `~/.dotfiles-tokens` | Token file |
| `XDG_CONFIG_HOME` | `~/.config` | Module choices go to `$XDG_CONFIG_HOME/dotfiles/` |
| `XDG_STATE_HOME` | `~/.local/state` | Update state and backups go to `$XDG_STATE_HOME/dotfiles/` |

Without a terminal and without `DOTFILES_ASSUME`, commands that need an answer change nothing and say so.

> **Careful:** `DOTFILES_ASSUME=yes` exported in your shell answers yes to every question, including the deletion of `~/.dotfiles` by `uninstall`. Set it for one command only.
