# Shell shortcuts

Aliases and functions added by the `source:*` and `omz:*` modules. Enable or disable a pack with [`dotfiles modules`](modules.md); `dotfiles help` prints the same list in your terminal.

## Git functions

Module `source:functions-git`.

| Command | What it does |
|---|---|
| `git-nb <branch>` | Create a branch and push it to `origin` |
| `git-eb <branch>` | Check out the latest state of a remote branch |
| `git-rmc <branch> <commit>` | Remove a commit that was already pushed |
| `git-cleaner` | Delete local branches already merged into the current one |
| `git-merged <commit>` | Show which branches contain a commit |
| `mdiff <branch> [file-pattern] [diff-options]` | Diff between the current branch and another, relative to master |
| `compare <branch>` | `--stat` diff between master and a branch (ancestor-aware) |
| `up` | `git pull` every repository found below the current directory |

```bash
git-nb feat/login          # new branch, pushed with upstream
git-merged 1a0ab14         # which branches already have this commit?
compare feat/login         # files changed on feat/login since it left master
```

## Git aliases

Module `source:aliases-git`, plus the `[alias]` section of `git/.gitconfig`.

| Shell alias | Expands to |
|---|---|
| `st` | `git st` (short status) |
| `gd` | `git diff` |
| `gut`, `got` | `git` (typo guards) |
| `lc1` | Last 10 commits, one line each |
| `lc2` | Last 10 commits with their body |
| `lc3` | Last 10 commits with the files they touched |

<img src="img/lc1.svg" alt="lc1 output: hash, author, relative date, refs and subject on one line" width="760">

| Git alias | Expands to |
|---|---|
| `git st` | `status -s` |
| `git co`, `git br`, `git ci`, `git cp` | `checkout`, `branch`, `commit`, `cherry-pick` |
| `git dc` | `diff --cached` |
| `git lc` | Last 5 commits, compact |
| `git lg`, `git lg1` | Graph of all branches (with file status for `lg1`) |
| `git sl`, `git sa`, `git ss` | `stash list`, `stash apply`, `stash save` |
| `git r`, `git r1`, `git r2` | `reset`, `reset HEAD^`, `reset HEAD^^` |
| `git rh`, `git rh1`, `git rh2` | Same with `--hard` |
| `git search <keyword>` | Search every commit |

## Release notes

Module `source:lc-release`.

`lc-release` lists the commits between two refs, skips merges, and groups them by [Conventional Commits](https://www.conventionalcommits.org) type (feat, fix, docs, refactor, perf, test, build, ci, chore, revert), with an emoji per type, short dates, `@author`, and links to your forge deduced from `origin`.

```bash
lc-release feature/my-ticket          # origin/main (or master)..feature/my-ticket
lc-release develop release            # what develop would bring to release
LC_RELEASE_LINK_MODE=md lc-release origin/release > notes.md
```

| Variable | Effect |
|---|---|
| `LC_RELEASE_LINK_MODE` | `osc8` (clickable links in the terminal, default on a TTY), `md` (Markdown, default when piped) or `off` |
| `LC_RELEASE_TICKET_FROM_BRANCH=1` | Find the ticket from the branch name when the message has none (can be slow) |
| `LC_RELEASE_DEBUG=1` | Print the detected URLs and range |

Run `git fetch --all` first so the refs are current.

For teams that track work in Mantis, the [Mantis](#mantis) module adds `mantis-release` (tickets between two refs) and `release-notes` (that list merged with `lc-release` output).

## Mantis

Module `source:mantis`, off by default. Needs `curl` and `jq`, plus `MANTIS_URL` and `MANTIS_TOKEN`, which `dotfiles modules` asks for when you enable it (see [var](var.md)). Choices open in `fzf` when it is installed, in a numbered list otherwise.

| Command | What it does |
|---|---|
| `mantis [ID] [full]` | Show a ticket: fields, description, steps, additional information, its 5 latest notes (every note with `full`) and the attachment names |
| `mantis-changes [ID]` | List every change of the ticket, oldest first |
| `mantis-list` | Choose one of your open tickets and show it. Piped, it prints one tab-separated line per ticket: ID, status, project, summary |
| `mantis-status [ID] [STATUS]` | Change the status. `STATUS` is a name or a label; without it, choose among those the workflow allows |
| `mantis-assign [ID] [USER]` | Assign the ticket. `USER` is a user name or a full name, among the people who can be assigned in the project; without it, choose among the people on the ticket, or type a name |
| `mantis-note [ID] [--public] [TEXT]` | Add a note from `TEXT`, stdin or `$EDITOR`. Private unless `--public`, which asks for confirmation |
| `mantis-open [ID]` | Open the ticket in the browser |

Without an ID, the commands use the number in the current branch name: `feat/`, `feature/`, `fix/`, `hotfix/` or `bugfix/` followed by the number, or the number first (`fix/12345-slug`, `12345-slug`). A single argument made of digits is always the ID. Quote the text of a note that starts with a number, and put `--` before one that starts with a dash.

```console
$ mantis 12345
#12345  Cart total is wrong
https://mantis.example.com/view.php?id=12345

Status    assigned
Priority  normal
Project   Shop
Reporter  Jane Doe
Handler   Al Smith

── Description ─────────────────────────────
  The total ignores the discount.

── Notes (7) ───────────────────────────────
2 older note(s): mantis 12345 full

Al Smith · 2026-12-14 15:40 · [private]
  Reproduced on staging.
...
```

```console
$ mantis-status 12345 resolved
✓ #12345 Cart total is wrong: assigned -> resolved
$ git log -3 --oneline | mantis-note 12345
✓ #12345 Cart total is wrong: private note added
```

In a script, a public note needs `DOTFILES_ASSUME=yes`. Exit status: `0` done, `1` failed or cancelled (nothing sent when you cancel), `2` wrong usage.

## smart-commit

Module `source:smart-commit`. Needs the [Claude Code](https://github.com/anthropics/claude-code) CLI.

`smart-commit` reads your pending changes and has Claude Code split them into atomic Conventional Commits (with gitmoji).

```bash
smart-commit                   # standard mode (Haiku)
smart-commit -s                # smart mode (Sonnet), for large or tangled diffs
smart-commit "fixes the login redirect"   # with a context note
```

## Files

Module `source:functions-files`.

| Command | What it does |
|---|---|
| `extract <file>` | Unpack any archive according to its extension (tar, gz, zip, 7z, rar...) |
| `copyfile <file>` | Copy a file's content to the clipboard |
| `zero-byte <dir>` | Find empty files |

## Network

Module `source:functions-network`.

| Command | What it does |
|---|---|
| `ssl <domain>` | Full certificate details |
| `ssl-test <domain>` | Certificate validity dates |
| `isdown <url>` | Send a HEAD request and show the response headers |

## Utils

Module `source:functions-utils`.

| Command | What it does |
|---|---|
| `genpwd <length>` | Random alphanumeric password |
| `grh <pattern>` | Recursive grep from the current directory |
| `giveme [user:group]` | Recursive `chown` of the current directory (default: you) |
| `say <text>` | Text to speech (macOS and Linux) |

```console
$ genpwd 24
94wi0No1w9So4TC740IKu34o
```

## System aliases

Module `source:aliases-system`, plus `aliases-macos` or `aliases-linux`.

| Alias | Expands to |
|---|---|
| `r`, `reload` | Reload `~/.zshrc` |
| `c` | `clear` |
| `cat` | `bat --style=plain` |
| `ls`, `ll`, `la` | `eza` with icons (`ll`: long listing with git status) |
| `..`, `...`, `....` | Go up one, two or three directories |
| `www` | `cd ~/Projects` |
| `please` | `sudo` |
| `root` | `sudo -i` |
| `ping` | `ping -c 5` |
| `header`, `headerc` | `curl -I`, `curl -I --compress` |
| `wget` | `wget -c` (resume) |
| `cpuinfo`, `meminfo` | CPU model and memory (per platform) |
| `psmem`, `psmem10`, `pscpu`, `pscpu10` | Processes sorted by memory or CPU (top 10) |

## Oh My Zsh plugins

Enabled by default: `git` (its own [aliases](https://github.com/ohmyzsh/ohmyzsh/tree/master/plugins/git)), `urltools` (`urlencode`, `urldecode`), `bgnotify` (notification when a long command ends). Optional: `docker`, `docker-compose`, `composer`, `sudo` (press Esc twice to prefix the command with `sudo`).
