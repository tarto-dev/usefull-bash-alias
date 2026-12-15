# dotfiles var

Manage the secrets loaded by your shell (API tokens, URLs), outside the repository.

## Synopsis

```bash
dotfiles var [list]
dotfiles var add KEY
dotfiles var update KEY
dotfiles var delete KEY
dotfiles var show KEY
dotfiles var sync
```

## Description

Tokens live in `~/.dotfiles-tokens`, mode 600, outside the repository, and `~/.zshrc` loads them as environment variables. The template is [`tokens.example`](../tokens.example).

| Subcommand | Effect |
|---|---|
| `list` (default) | Lists keys with masked values, or `(disabled)` |
| `add KEY` | Adds a token. The value is typed without echo and never lands in your shell history |
| `update KEY` | Changes an existing token, same input |
| `delete KEY` | Removes a token after confirmation |
| `show KEY` | Prints the value in clear after confirmation |
| `sync` | Creates or completes the file from the template, fixes its permissions, reports empty values and leaks |

Keys must match `^[A-Z_][A-Z0-9_]*$`.

**Masking.** A value of 24 characters or more shows its first and last 5 characters; a shorter one only shows its length.

**Leak check.** `sync` searches the repository and its whole history for each value. A value found there is compromised: revoke it and set a new one. A key preceded by `# dotfiles:public` in the template (a URL, for instance) is not secret and is skipped.

## Tokens and modules

A `# dotfiles:modules` line in the template ties a key to one or more modules: `MANTIS_URL` and `MANTIS_TOKEN` belong to `source:mantis`.

- `sync` only adds such a key while one of its modules is enabled.
- Disabling the last module that needs a key comments its line: `# dotfiles:off export MANTIS_TOKEN='...'`. The value stays in the file, but your shell, and any script outside the dotfiles that reads the variable, no longer gets it. A value that spans several lines is left active, with a warning.
- Enabling the module again brings the value back as it was.
- `update` or `add` on a disabled key makes it active again; `show` and `delete` work on it, and `sync` still checks it for leaks.

Keys are only touched when a module changes state: a `MANTIS_TOKEN` you set for another tool stays as it is while the module is off.

## Examples

```console
$ dotfiles var add MANTIS_TOKEN
Value:
✓ MANTIS_TOKEN = AbCdE…rStUv
```

```console
$ dotfiles var
MANTIS_URL  https…e.com
MANTIS_TOKEN  AbCdE…vWxYz
HF_TOKEN  (12 characters)
```

```console
$ dotfiles var show HF_TOKEN
⚠ The value will be shown in clear on screen.
Show HF_TOKEN? [y/N] y
hf_demo12345
```

First sync on a new machine:

```console
$ dotfiles var sync
✓ Created: /home/you/.dotfiles-tokens
Added: HF_TOKEN
⚠ HF_TOKEN: empty (dotfiles var update HF_TOKEN)
✓ Token file up to date.
```

In a script, `delete` needs `DOTFILES_ASSUME=yes`:

```bash
DOTFILES_ASSUME=yes dotfiles var delete HF_TOKEN
```

## Adding a token to the template

Add it to `tokens.example`, with a comment saying where to create and revoke it, then run `dotfiles var sync` on each machine: the key is added empty, existing values are untouched.

```bash
# Hugging Face token (pyannote transcription). Create and revoke: https://huggingface.co/settings/tokens
export HF_TOKEN=''
```

If only some modules use it, add their ids right above the key, separated by commas without spaces:

```bash
# dotfiles:modules source:mantis
export MANTIS_TOKEN=''
```

## Exit status

`sync` returns `3` when a value is compromised.

## Files

`~/.dotfiles-tokens` (or `$DOTFILES_TOKENS_FILE`), and the template `~/.dotfiles/tokens.example`.

## See also

[install](install.md), [update](update.md)
