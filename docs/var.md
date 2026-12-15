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
| `list` (default) | Lists keys with masked values |
| `add KEY` | Adds a token. The value is typed without echo and never lands in your shell history |
| `update KEY` | Changes an existing token, same input |
| `delete KEY` | Removes a token after confirmation |
| `show KEY` | Prints the value in clear after confirmation |
| `sync` | Creates or completes the file from the template, fixes its permissions, reports empty values and leaks |

Keys must match `^[A-Z_][A-Z0-9_]*$`.

**Masking.** A value of 24 characters or more shows its first and last 5 characters; a shorter one only shows its length.

**Leak check.** `sync` searches the repository and its whole history for each value. A value found there is compromised: revoke it and set a new one. A key preceded by `# dotfiles:public` in the file (a URL, for instance) is not secret and is skipped.

## Examples

```console
$ dotfiles var add MANTIS_TOKEN
Valeur :
✓ MANTIS_TOKEN = (32 caractères)
```

```console
$ dotfiles var
MANTIS_URL  https…e.com
MANTIS_TOKEN  AbCdE…vWxYz
HF_TOKEN  (12 caractères)
```

```console
$ dotfiles var show HF_TOKEN
⚠ La valeur va s'afficher en clair à l'écran.
Afficher HF_TOKEN ? [o/N] o
hf_demo12345
```

First sync on a new machine:

```console
$ dotfiles var sync
✓ Créé : /home/you/.dotfiles-tokens
Ajouté : MANTIS_URL
Ajouté : MANTIS_TOKEN
Ajouté : HF_TOKEN
⚠ MANTIS_URL : vide (dotfiles var update MANTIS_URL)
⚠ MANTIS_TOKEN : vide (dotfiles var update MANTIS_TOKEN)
⚠ HF_TOKEN : vide (dotfiles var update HF_TOKEN)
✓ Fichier de tokens à jour.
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

## Exit status

`sync` returns `3` when a value is compromised.

## Files

`~/.dotfiles-tokens` (or `$DOTFILES_TOKENS_FILE`), and the template `~/.dotfiles/tokens.example`.

## See also

[install](install.md), [update](update.md)
