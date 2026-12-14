# usefull-bash-alias

Configuration zsh personnelle : alias, fonctions et outils, pilotés par la commande `dotfiles`. Fonctionne sur macOS, Linux (apt, dnf, pacman) et WSL.

## Installation

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/claralicious/usefull-bash-alias/master/install.sh)"
```

L'installeur :

1. installe le minimum (Homebrew sur macOS, git, zsh, curl, Oh My Zsh) ;
2. clone le dépôt dans `~/.dotfiles` (`DOTFILES_DIR` pour changer) à la dernière release ;
3. déplace vos fichiers existants (`~/.zshrc`, `~/.gitconfig`, `~/.bashrc`...) dans `~/.dotfiles_backup_<date>` ;
4. lance `dotfiles install` : liens `~/.zshrc` et `~/.gitconfig`, fichiers locaux, fichier de tokens, choix des modules, installation des outils, zsh en shell de connexion (après confirmation).

Ouvrez ensuite un nouveau terminal. Relancer `install.sh` réinstalle sans rien écraser : les fichiers existants sont d'abord déplacés dans `~/.dotfiles_backup_<date>/`. Si vous lancez `dotfiles install` directement, un vrai fichier à la place d'un lien est renommé en `*.bak-<date>`.

## Commandes

| Commande | Rôle |
|---|---|
| `dotfiles install` | Première installation ou réinstallation |
| `dotfiles update [--yes]` | Vérifie maintenant et propose la mise à jour (`--yes` : sans confirmation) |
| `dotfiles rollback [SAUVEGARDE]` | Revient à la dernière sauvegarde, ou à celle donnée |
| `dotfiles modules` | Rouvre la liste des modules |
| `dotfiles var [list]` | Liste les clés du fichier de tokens, valeurs masquées |
| `dotfiles var add KEY` | Ajoute un token (saisie masquée) |
| `dotfiles var update KEY` | Modifie un token existant |
| `dotfiles var delete KEY` | Supprime un token après confirmation |
| `dotfiles var show KEY` | Affiche la valeur en clair après confirmation |
| `dotfiles var sync` | Crée ou complète le fichier de tokens, corrige les droits, signale les fuites |
| `dotfiles release X.Y.Z` | Mainteneur : publie une release (voir plus bas) |
| `dotfiles check` (ou `doctor`) | Vérifie que les modules activés sont installés et propose d'installer ce qui manque, un par un |
| `dotfiles fix` | Installe tous les modules activés manquants, sans question |
| `dotfiles uninstall` | Désinstalle : retire les liens, restaure vos anciens fichiers (voir plus bas) |
| `dotfiles help` | Aide, avec la liste des raccourcis shell |

Les anciennes commandes restent disponibles comme alias : `dotfiles-update`, `dotfiles-check`, `dotfiles-install-requirements` (= `dotfiles modules`) et `dotfiles-help`.

## Modules

Chaque plugin, alias, fonction ou outil est un module que vous activez à la carte. Le catalogue est dans `modules.conf` (identifiant, type, cible, activé par défaut, système, description). Les modules limités à un système (`macos`, `linux`, `wsl`) ne sont proposés que là.

`dotfiles modules` affiche la liste. Avec fzf 0.45 ou plus récent, c'est une liste à cocher (Tab pour cocher ou décocher, Entrée pour valider, Échap pour annuler). Sinon, une question o/n par module. La présélection reprend vos choix actuels ; les modules jamais vus sont présélectionnés selon leur valeur par défaut. Sans terminal, rien n'est modifié (`DOTFILES_ASSUME=defaults` accepte la présélection).

Votre choix est stocké dans `~/.config/dotfiles/` (`modules.enabled`, `modules.known`). Quand une release ajoute des modules, ils vous sont proposés une fois, sans toucher à vos choix précédents.

## Tokens

Les secrets vivent dans `~/.dotfiles-tokens` (mode 600, hors dépôt), chargé par `~/.zshrc`. Le modèle est `tokens.example` : `dotfiles var sync` le copie, ajoute les clés manquantes sans toucher aux valeurs existantes et signale celles qui sont vides.

```bash
dotfiles var add MANTIS_TOKEN   # saisie masquée, rien dans l'historique
dotfiles var                    # MANTIS_TOKEN  AbCdE…vWxYz
                                # HF_TOKEN      (12 caractères)
```

Un token d'au moins 24 caractères s'affiche partiellement (5 premiers et 5 derniers), un token plus court affiche seulement sa longueur. `sync` cherche aussi chaque valeur dans le dépôt et son historique : une valeur trouvée est compromise et doit être révoquée.

## Configuration personnelle

`~/.zshrc.local` est chargé en dernier par `~/.zshrc`. Il est créé à l'installation, jamais versionné ni écrasé. Mettez-y vos variables et alias propres à la machine, mais pas vos secrets (voir Tokens). `~/.gitconfig.local` joue le même rôle pour git.

Alias SSH : `ssh/aliases.zsh` est ignoré par git et créé vide à l'installation. Remplissez-le avec vos alias.

## Mises à jour et retour arrière

Les mises à jour suivent les releases (tags `vX.Y.Z`), pas les commits de `master`. Une fois par jour, un fetch silencieux en arrière-plan repère les nouvelles releases. Au premier prompt suivant, le changelog s'affiche et la question est posée : `o` met à jour, `N` refuse, `p` (« plus tard ») ne repose pas la question pendant 24 h.

La mise à jour est refusée, avec la raison, si `~/.dotfiles` contient des modifications non commitées, une HEAD détachée ou des commits non poussés. `dotfiles update` fait la même chose à la demande.

`dotfiles update` (et l'alias `dotfiles-update`) ne suit que les releases : sur une machine où vous développez les dotfiles, récupérez les commits non publiés avec `git -C ~/.dotfiles pull`.

Avant chaque mise à jour, une sauvegarde est écrite dans `~/.local/state/dotfiles/backups/` (les 5 dernières sont gardées) : le commit courant, `~/.config/dotfiles`, `~/.dotfiles-tokens`, `~/.zshrc` et `~/.gitconfig`. Si la mise à jour échoue, le retour arrière est automatique.

Pour revenir en arrière à la main :

```bash
dotfiles rollback                    # dernière sauvegarde
dotfiles rollback 20261214-093000    # une sauvegarde précise
```

Le retour est refusé si des commits locaux seraient perdus ou si l'arbre n'est pas propre. Les fichiers modifiés depuis la sauvegarde sont conservés à côté, en `*.before-rollback`.

## Désinstallation

```bash
dotfiles uninstall
```

La commande résume ce qu'elle va faire et demande une confirmation (non par défaut). Sans terminal, elle refuse et ne touche à rien (`DOTFILES_ASSUME=yes` pour confirmer sans question). Attention : une variable `DOTFILES_ASSUME=yes` exportée dans votre shell répond oui à toutes les questions, suppression de `~/.dotfiles` comprise.

Elle supprime `~/.zshrc` et `~/.gitconfig` seulement s'ils sont des liens vers `~/.dotfiles` : tout autre fichier est laissé en place et signalé. Pour chaque lien supprimé, votre ancien fichier est recopié depuis la sauvegarde `~/.dotfiles_backup_<date>` la plus récente qui le contient, sinon depuis le `*.bak-<date>` le plus récent. Les sauvegardes restent en place. `~/.bashrc`, `~/.bash_profile`, `~/.bash_aliases` et `~/.bash_functions` sont aussi restaurés depuis cette sauvegarde s'ils sont absents. Un fichier existant n'est jamais écrasé.

Une seconde question (non par défaut) propose de supprimer `~/.dotfiles`, `~/.config/dotfiles` et `~/.local/state/dotfiles` (qui contient les sauvegardes des mises à jour). Avant cette question, la commande signale ce qui serait perdu : modifications non commitées, commits non poussés, stash et fichiers non versionnés. Vos alias SSH (`ssh/aliases.zsh`) sont d'abord copiés vers `~/.dotfiles-ssh-aliases.zsh`, sans jamais écraser un fichier existant. Rien n'est supprimé si votre fichier de tokens ou vos fichiers `.local` se trouvent dans l'un de ces dossiers.

Restent en place, listés à la fin pour que vous les supprimiez à la main : `~/.dotfiles-tokens`, `~/.zshrc.local`, `~/.gitconfig.local`, `~/.dotfiles-ssh-aliases.zsh` et les sauvegardes. Le shell de connexion n'est pas modifié : pour revenir à bash, lancez `chsh -s /bin/bash`. Ouvrez ensuite un nouveau terminal. Sans `~/.zshrc`, zsh lance son assistant de première configuration.

## Publier une release (mainteneur)

Depuis `~/.dotfiles`, sur une branche poussée et identique à son amont :

```bash
dotfiles release 1.2.0
```

La commande vérifie le format `X.Y.Z` et que la version dépasse la précédente, crée le tag annoté `v1.2.0` (message = commits depuis la release précédente, c'est le changelog affiché aux utilisateurs), le pousse, puis crée la release GitHub si `gh` est installé.

## WSL

WSL est détecté automatiquement. Les modules `linux` s'appliquent (`aliases-linux`) et les paquets passent par le gestionnaire de la distribution.

## Structure

```
.
├── install.sh              # Installeur (macOS + Linux + WSL)
├── bin/dotfiles            # La commande dotfiles
├── lib/                    # Code de la commande (modules, tokens, update...)
├── modules.conf            # Catalogue des modules
├── tokens.example          # Modèle du fichier de tokens
├── git/.gitconfig          # Config git (liée vers ~/.gitconfig)
├── zsh/.zshrc              # Config zsh (liée vers ~/.zshrc)
├── aliases/                # system, git, macos, linux
├── functions/              # git, lc-release, files, network, utils
├── ext/                    # dotfiles.zsh, smart-commit, mantis-release, release-notes.sh
└── ssh/aliases.zsh         # Alias SSH locaux (ignoré par git)
```

## Fonctions utiles

| Fonction | Usage |
|---|---|
| `lc-release <branche>` | Changelog depuis master vers une branche |
| `smart-commit` | Commits atomiques via Claude Code |
| `extract <file>` | Extraction automatique selon l'extension |
| `copyfile <file>` | Copie dans le presse-papiers |
| `ssl <domaine>` | Détails du certificat SSL |
| `genpwd <n>` | Génère un mot de passe aléatoire |
| `git-nb <branche>` | Crée et pousse une nouvelle branche |
| `git-cleaner` | Supprime les branches locales déjà fusionnées |

`dotfiles help` liste tous les raccourcis.
