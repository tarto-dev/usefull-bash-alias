#!/usr/bin/env bash
here=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$here")
. "$here/assert.sh"
export DOTFILES_DIR="$ROOT"
. "$ROOT/lib/common.sh"
. "$ROOT/lib/modules.sh"

TSV="$ROOT/lib/i18n/fr.tsv"

# _specs FMT: the printf conversions of FMT, in order (%s %d...), %% excluded.
_specs() { printf '%s' "$1" | sed 's/%%//g' | grep -oE '%[-0-9.]*[a-z]' | tr '\n' ' '; }

# Literal messages passed to the translating helpers in the code, help rows and zsh hints included.
_msgids() {
  local f
  grep -rhoE 'df_(info|ok|warn|err|t|tr) "([^"\\]|\\.)*"' "$ROOT/lib" "$ROOT/bin" "$ROOT/ext/mantis.sh" \
    | sed -E 's/^df_[a-z]+ "//; s/"$//; s/\\"/"/g; s/\\\$/$/g'
  grep -rhoE "(df_(t|tr)|_tr) '[^']*'" "$ROOT/lib" "$ROOT/bin" "$ROOT/ext" | sed -E "s/^[a-z_]+ '//; s/'\$//"
  for f in bin/dotfiles ext/mantis.sh; do
    sed -n "/<<'USAGE'/,/^USAGE/p" "$ROOT/$f" | sed '1d;$d' | cut -d';' -f2
  done
  grep -hoE 'echo "[a-z][a-z ]+"; return 0' "$ROOT/lib/update.sh" | sed -E 's/^echo "//; s/"; return 0$//'
  grep -v '^#' "$ROOT/modules.conf" | grep '|' | cut -d'|' -f6
}

test_catalog_format() {
  assert_eq "" "$(awk -F'\t' 'NF != 2 { print NR ": " $0 }' "$TSV")" "two tab-separated fields per line"
  assert_eq "" "$(cut -f1 "$TSV" | sort | uniq -d)" "no duplicate English key"
}

test_catalog_same_placeholders() {
  local en fr bad=''
  while IFS="$(printf '\t')" read -r en fr; do
    [ "$(_specs "$en")" = "$(_specs "$fr")" ] || bad="$bad
$en"
  done < "$TSV"
  assert_eq "" "$bad" "every translation keeps the printf conversions of its English key"
}

test_every_message_translated() {
  local m missing=''
  while IFS= read -r m; do
    case "$m" in '' | '$'*) continue ;; esac # variables (dynamic ids) are checked where they are built
    cut -f1 "$TSV" | grep -qxF -- "$m" || missing="$missing
$m"
  done <<EOF
$(_msgids | sort -u)
EOF
  assert_eq "" "$missing" "every literal message has a French translation"
  [ "$(_msgids | sort -u | grep -c .)" -gt 150 ] && T_PASS=$((T_PASS + 1)) || _t_fail "message extraction finds the messages (got $(_msgids | sort -u | grep -c .))"
}

test_language_detection() {
  assert_eq fr "$(DOTFILES_LANG=fr df_lang)" "DOTFILES_LANG wins"
  assert_eq en "$(DOTFILES_LANG= LC_ALL= LC_MESSAGES= LANG=en_US.UTF-8 df_lang)" "English locale"
  assert_eq fr "$(DOTFILES_LANG= LC_ALL= LC_MESSAGES= LANG=fr_FR.UTF-8 df_lang)" "French locale"
  assert_eq en "$(DOTFILES_LANG= LC_ALL=C LANG=fr_FR.UTF-8 df_lang)" "LC_ALL before LANG"
  assert_eq en "$(DOTFILES_LANG= LC_ALL= LC_MESSAGES= LANG= df_lang)" "no locale: English"
}

test_translated_output() {
  assert_eq "⚠ Sélection annulée" "$(DF_LANG=fr df_warn 'Selection cancelled' 2>&1)" "French message"
  assert_eq "✓ tool:fzf installé" "$(DF_LANG=fr df_ok '%s installed' tool:fzf)" "French with an argument"
  assert_eq "unknown id" "$(DF_LANG=fr df_tr 'unknown id')" "missing translation falls back to English"
  assert_eq "[O/n]" "$(DF_LANG=fr df_tr '[Y/n]')" "confirm hint translated"
  assert_eq "Thème Powerlevel10k" "$(DF_LANG=fr df_module_field script:p10k description)" "module description translated"
}

test_values_are_not_formats() {
  assert_eq "✓ 100% a\\b" "$(df_ok '%s' '100% a\b')" "% and backslash in a value printed as is"
}

run_tests
