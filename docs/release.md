# dotfiles release

Maintainer command: tag and publish a release that every machine will be offered.

## Synopsis

```bash
dotfiles release X.Y.Z
```

## Description

Run it from `~/.dotfiles`, on a branch that is pushed and identical to its upstream. The command:

1. checks the version format (`X.Y.Z`, with or without a leading `v`) and that it is greater than the latest release;
2. checks that the working tree is clean and that there are commits since the latest release;
3. creates the annotated tag `vX.Y.Z`. Its message is the list of commits since the previous release: this is the changelog users see before updating;
4. pushes the tag;
5. creates the GitHub release if `gh` is installed.

Follow [Semantic Versioning](https://semver.org): a `fix` is a patch, a `feat` a minor version, a breaking change a major version. Edit the GitHub release notes afterwards if you want more than the commit list (`gh release edit vX.Y.Z --notes-file notes.md`).

## Examples

```console
$ dotfiles release 1.3.0
✓ Tag v1.3.0 publié.
https://github.com/claralicious/usefull-bash-alias/releases/tag/v1.3.0
```

```console
$ dotfiles release 1.2
✗ Version invalide : « 1.2 ». Format attendu : X.Y.Z (ex. dotfiles release 1.2.0).
```

```console
$ dotfiles release 1.0.0
✗ v1.0.0 doit être supérieure à la dernière release v1.3.0.
```

## Exit status

`0` published, `1` refused (nothing tagged), `2` invalid version.

## See also

[update](update.md)
