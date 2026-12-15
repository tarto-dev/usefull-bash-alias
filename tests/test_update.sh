#!/usr/bin/env bash
here=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$here")
. "$here/assert.sh"

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset DOTFILES_ASSUME DOTFILES_TOKENS_FILE DOTFILES_CHECK_INTERVAL DOTFILES_TEST_FAIL_AFTER_MERGE ZSH_CUSTOM
W="$TMP/w"
export HOME="$W/home" XDG_CONFIG_HOME="$W/cfg" XDG_STATE_HOME="$W/state" DOTFILES_DIR="$W/user"

# No network, no real gh: keep git, drop every PATH entry that has a gh.
mkdir -p "$TMP/bin"; ln -s "$(command -v git)" "$TMP/bin/git"
p="$TMP/bin"; old_ifs=$IFS; IFS=:
for d in $PATH; do [ -x "$d/gh" ] || p="$p:$d"; done
IFS=$old_ifs; export PATH="$p"

. "$ROOT/lib/common.sh"
for f in "$ROOT"/lib/*.sh; do . "$f"; done

DF="$ROOT/bin/dotfiles"
U="$W/user"; PUB="$W/pub"; ORIGIN="$W/origin.git"
g() { git -C "$U" "$@"; }

# Template origin: the worktree's files as they are now (the code under test runs from the user
# clone after a merge), tagged v1.0.0.
TPL="$TMP/tpl.git"
mkdir -p "$TMP/seed"
(cd "$ROOT" && git ls-files -co --exclude-standard | while read -r f; do [ -e "$f" ] && echo "$f"; done \
  | tar -cf - -T -) | tar -x -C "$TMP/seed"
git -c init.defaultBranch=master init -q "$TMP/seed"
git -C "$TMP/seed" add -A && git -C "$TMP/seed" commit -qm "initial"
git -C "$TMP/seed" tag -a v1.0.0 -m "Release v1.0.0"
git clone -q --bare "$TMP/seed" "$TPL"

fresh() {
  rm -rf "$W"; mkdir -p "$HOME" "$DF_CONFIG"
  cp -R "$TPL" "$ORIGIN"
  git clone -q "$ORIGIN" "$PUB"; git clone -q "$ORIGIN" "$U"
  # No new modules unless a test publishes one.
  df_modules_available > "$DF_CONFIG/modules.known"; : > "$DF_CONFIG/modules.enabled"
  ( umask 077; echo "export MY_KEY='keep me'" > "$DF_TOKENS" )
}

# publish TAG [MODULE_LINE]: publisher commits, tags and pushes master + tag.
publish() {
  echo "$1" >> "$PUB/NOTES"
  [ -z "${2:-}" ] || echo "$2" >> "$PUB/modules.conf"
  git -C "$PUB" add -A && git -C "$PUB" commit -qm "feat: change for $1"
  git -C "$PUB" tag -a "$1" -m "Release $1"
  git -C "$PUB" push -q origin master "$1"
}

sha() { git -C "$1" rev-parse "$2^{commit}"; }

test_detects_new_release() {
  fresh; publish v1.1.0
  assert_eq "" "$(df_release_available)" "nothing before fetch"
  assert_status 0 "_check-bg exit 0" -- "$DF" _check-bg
  local i=0; while [ "$i" -lt 50 ] && [ -z "$(g tag -l v1.1.0)" ]; do sleep 0.1; i=$((i + 1)); done
  assert_eq v1.1.0 "$(df_release_available)" "v1.1.0 proposed after background fetch"
  assert_contains "$(cat "$DF_STATE/state")" "last_check=" "last_check written"
  local before; before=$(cat "$DF_STATE/state")
  "$DF" _check-bg
  assert_eq "$before" "$(cat "$DF_STATE/state")" "no second check within the interval"
}

test_latest_tag_ignores_non_semver() {
  fresh
  g tag v2.0; g tag v3.0.0-rc1; g tag v1.10.0; g tag v1.9.0
  assert_eq v1.10.0 "$(df_latest_tag)" "numeric order, vX.Y.Z only"
}

test_no_proposal_when_head_ahead_of_tag() {
  fresh; publish v1.1.0
  g fetch -q --tags origin; g merge -q --ff-only v1.1.0
  echo local > "$U/LOCAL"; g add LOCAL; g commit -qm "wip on master"; g push -q origin master
  local head; head=$(g rev-parse HEAD)
  assert_eq "" "$(df_release_available)" "tag already in HEAD"
  local out; out=$(DOTFILES_ASSUME=yes "$DF" update 2>&1); local rc=$?
  assert_eq 0 "$rc" "update exit 0"
  assert_contains "$out" "Already up to date" "already up to date"
  assert_eq "$head" "$(g rev-parse HEAD)" "HEAD never moves backwards"
}

test_check_silent_offline_and_no_tags() {
  fresh
  g remote set-url origin "$TMP/missing.git"
  local out; out=$("$DF" _check-bg 2>&1); local rc=$?
  assert_eq 0 "$rc" "offline _check-bg exit 0"
  assert_eq "" "$out" "offline _check-bg silent"
  out=$("$DF" update 2>&1); rc=$?
  assert_eq 1 "$rc" "offline update exit 1"
  assert_contains "$out" "git fetch" "offline update explains"
  g tag -d v1.0.0 >/dev/null
  out=$(DOTFILES_ASSUME=yes "$DF" _first-prompt 2>&1); rc=$?
  assert_eq 0 "$rc" "no tags _first-prompt exit 0"
  assert_eq "" "$out" "no tags: nothing printed"
}

test_first_prompt_noop_without_tty() {
  fresh; publish v1.1.0; g fetch -q --tags origin
  rm -rf "$DF_CONFIG"
  local out; out=$("$DF" _first-prompt </dev/null 2>&1)
  assert_eq "" "$out" "no output without tty"
  assert_eq no "$([ -e "$DF_CONFIG" ] || [ -e "$DF_STATE" ] && echo yes || echo no)" "no state change"
}

test_first_prompt_offers_new_modules() {
  fresh
  publish v1.1.0 "omz:testmod|omz|testmod|on|all|Module de test"
  g fetch -q --tags origin; g merge -q --ff-only v1.1.0
  local out; out=$(DOTFILES_ASSUME=defaults "$DF" _first-prompt 2>&1)
  assert_contains "$out" "New modules available" "new modules announced"
  assert_contains "$(cat "$DF_CONFIG/modules.enabled")" "omz:testmod" "default-on module enabled"
}

test_update_fast_forwards() {
  fresh; publish v1.1.0 "omz:testmod|omz|testmod|on|all|Module de test"
  local out; out=$(DOTFILES_ASSUME=defaults "$DF" update --yes 2>&1); local rc=$?
  assert_eq 0 "$rc" "update exit 0"
  assert_contains "$out" "feat: change for v1.1.0" "changelog shown"
  assert_eq "$(sha "$U" v1.1.0)" "$(g rev-parse HEAD)" "HEAD = v1.1.0"
  assert_eq master "$(g symbolic-ref --short HEAD 2>/dev/null)" "branch still attached"
  local bk; bk=$(ls -d "$DF_STATE"/backups/* | tail -n1)
  assert_eq "$(sha "$U" v1.0.0)" "$(cat "$bk/sha" 2>/dev/null)" "backup sha"
  assert_file_mode 700 "$bk"
  assert_eq "$U/zsh/.zshrc" "$(readlink "$HOME/.zshrc")" ".zshrc linked"
  assert_contains "$(cat "$DF_CONFIG/modules.enabled")" "omz:testmod" "new module selected"
  assert_contains "$(cat "$DF_TOKENS")" "MY_KEY='keep me'" "tokens kept"
}

test_update_runs_new_code_after_merge() {
  fresh
  printf '\ndf_install_testinst() { : > "$HOME/testinst.marker"; }\n' >> "$PUB/lib/installers.sh"
  publish v1.1.0 "script:testinst|script|df_install_testinst|on|all|Installeur présent seulement dans v1.1.0"
  local rc; DOTFILES_ASSUME=defaults "$DF" update --yes >/dev/null 2>&1; rc=$?
  assert_eq 0 "$rc" "update exit 0"
  assert_eq yes "$([ -f "$HOME/testinst.marker" ] && echo yes || echo no)" "installer from the new lib ran"
}

test_update_survives_a_failed_token_sync() {
  fresh; publish v1.1.0
  local out rc; out=$(DOTFILES_TOKENS_FILE="$W/no-such-dir/tokens" DOTFILES_ASSUME=defaults "$DF" update --yes 2>&1); rc=$?
  assert_eq 0 "$rc" "exit 0"; assert_contains "$out" "dotfiles var sync" "warns with the command to run again"
  assert_eq "$(sha "$U" v1.1.0)" "$(g rev-parse HEAD)" "not rolled back"
}

test_update_refuses_dirty_tree() {
  fresh; publish v1.1.0
  local head out rc; head=$(g rev-parse HEAD)
  echo junk > "$U/untracked.txt"
  out=$("$DF" update --yes 2>&1); rc=$?
  assert_eq 1 "$rc" "untracked file: exit 1"
  assert_contains "$out" "untracked.txt" "names the file"
  rm "$U/untracked.txt"; echo "# edit" >> "$U/README.md"
  assert_status 1 "modified file: exit 1" -- "$DF" update --yes
  assert_eq "$head" "$(g rev-parse HEAD)" "HEAD unchanged"
  assert_eq no "$([ -d "$DF_STATE/backups" ] && echo yes || echo no)" "no backup made"
}

test_update_refuses_unpushed_commit() {
  fresh; publish v1.1.0
  echo local > "$U/LOCAL"; g add LOCAL; g commit -qm "unpushed"
  local head out rc; head=$(g rev-parse HEAD)
  out=$("$DF" update --yes 2>&1); rc=$?
  assert_eq 1 "$rc" "exit 1"
  assert_contains "$out" "unpushed" "lists the unpushed commit"
  assert_eq "$head" "$(g rev-parse HEAD)" "HEAD unchanged"
}

test_update_without_tty_needs_yes() {
  fresh; publish v1.1.0
  local out rc; out=$("$DF" update </dev/null 2>&1); rc=$?
  assert_eq 1 "$rc" "exit 1 without --yes and without tty"
  assert_contains "$out" "--yes" "names the flag"
  assert_eq "$(sha "$U" v1.0.0)" "$(g rev-parse HEAD)" "HEAD unchanged"
}

test_failed_update_rolls_back() {
  fresh; publish v1.1.0
  local tokens; tokens=$(cat "$DF_TOKENS")
  local out rc; out=$(DOTFILES_TEST_FAIL_AFTER_MERGE=1 "$DF" update --yes 2>&1); rc=$?
  assert_eq 1 "$rc" "exit 1"
  assert_eq "$(sha "$U" v1.0.0)" "$(g rev-parse HEAD)" "HEAD back to v1.0.0"
  assert_eq master "$(g symbolic-ref --short HEAD 2>/dev/null)" "branch still attached"
  assert_eq "$tokens" "$(cat "$DF_TOKENS")" "tokens identical"
  assert_contains "$out" "Back to" "rollback announced"
}

test_failed_merge_does_not_roll_back() {
  fresh; publish v1.1.0
  # Another terminal completes the same update while our own merge fails (index.lock...).
  mkdir -p "$TMP/racebin"
  printf '#!/bin/sh\ncase " $* " in *" merge "*) "%s" "$@"; exit 128 ;; esac\nexec "%s" "$@"\n' \
    "$TMP/bin/git" "$TMP/bin/git" > "$TMP/racebin/git"; chmod +x "$TMP/racebin/git"
  local out rc; out=$(PATH="$TMP/racebin:$PATH" "$DF" update --yes 2>&1); rc=$?
  assert_eq 1 "$rc" "exit 1"
  assert_eq "$(sha "$U" v1.1.0)" "$(g rev-parse HEAD)" "the other terminal's update is kept"
  assert_not_contains "$out" "Back to" "no rollback after a failed merge"
  assert_not_contains "$out" "nothing changed" "no false claim that nothing changed"
  assert_contains "$out" "check \"git status\"" "points to git status"
}

test_rollback_restores() {
  fresh; publish v1.1.0 "omz:testmod|omz|testmod|on|all|Module de test"
  local en kn tk; en=$(cat "$DF_CONFIG/modules.enabled"); kn=$(cat "$DF_CONFIG/modules.known"); tk=$(cat "$DF_TOKENS")
  echo "real rc" > "$HOME/.zshrc"
  DOTFILES_ASSUME=defaults "$DF" update --yes >/dev/null 2>&1
  echo "export NEW_KEY='added after update'" >> "$DF_TOKENS"
  echo "tool:extra" >> "$DF_CONFIG/modules.enabled"
  local out rc; out=$("$DF" rollback 2>&1); rc=$?
  assert_eq 0 "$rc" "rollback exit 0"
  assert_contains "$out" "Back to $(git -C "$U" rev-parse --short "v1.0.0^{commit}")" "message"
  assert_eq "$(sha "$U" v1.0.0)" "$(g rev-parse HEAD)" "HEAD = v1.0.0"
  assert_eq master "$(g symbolic-ref --short HEAD 2>/dev/null)" "branch still attached"
  assert_eq "$en" "$(cat "$DF_CONFIG/modules.enabled")" "modules.enabled restored"
  assert_eq "$kn" "$(cat "$DF_CONFIG/modules.known")" "modules.known restored"
  assert_eq "$tk" "$(cat "$DF_TOKENS")" "tokens restored"
  assert_file_mode 600 "$DF_TOKENS"
  assert_eq "real rc" "$([ -L "$HOME/.zshrc" ] && echo link || cat "$HOME/.zshrc")" "real .zshrc restored"
  local bk; bk=$(ls -d "$DF_STATE"/backups/* | tail -n1)
  assert_contains "$(cat "$bk/tokens.before-rollback" 2>/dev/null)" "NEW_KEY='added after update'" "pre-rollback tokens kept"
  assert_file_mode 600 "$bk/tokens.before-rollback"
  assert_contains "$(cat "$bk/config.before-rollback/modules.enabled" 2>/dev/null)" "tool:extra" "pre-rollback config kept"
  assert_contains "$out" "$bk/tokens.before-rollback" "says where the copy is"
}

test_rollback_keeps_local_commits() {
  fresh; publish v1.1.0
  DOTFILES_ASSUME=defaults "$DF" update --yes >/dev/null 2>&1
  echo local > "$U/LOCAL"; g add LOCAL; g commit -qm "local work"
  local head; head=$(g rev-parse HEAD)
  assert_status 1 "rollback refused" -- "$DF" rollback
  assert_eq "$head" "$(g rev-parse HEAD)" "local commit kept"
  assert_status 1 "no backup: exit 1" -- env XDG_STATE_HOME="$TMP/none" "$DF" rollback
}

test_backup_prune() {
  fresh
  local i=0; while [ "$i" -lt 7 ]; do df_backup >/dev/null; i=$((i + 1)); done
  assert_eq 5 "$(ls "$DF_STATE/backups" | wc -l | tr -d ' ')" "5 backups kept"
}

test_snooze() {
  fresh; publish v1.1.0; g fetch -q --tags origin
  local out; out=$(DOTFILES_ASSUME=later "$DF" _first-prompt 2>&1)
  assert_contains "$out" "v1.0.0 → v1.1.0" "versions shown"
  assert_contains "$out" "feat: change for v1.1.0" "changelog shown"
  assert_contains "$out" "Update now?" "question asked"
  assert_contains "$(cat "$DF_STATE/state")" "snooze_until=" "snooze written"
  out=$(DOTFILES_ASSUME=yes "$DF" _first-prompt 2>&1)
  assert_not_contains "$out" "Update now" "not asked again before the interval"
  assert_eq "$(sha "$U" v1.0.0)" "$(g rev-parse HEAD)" "no update while snoozed"
  _df_state_set snooze_until 0
  out=$(DOTFILES_ASSUME=yes "$DF" _first-prompt 2>&1)
  assert_eq "$(sha "$U" v1.1.0)" "$(g rev-parse HEAD)" "answer o updates once the snooze is over"
}

test_first_prompt_blocked_update_is_one_line() {
  fresh; publish v1.1.0; g fetch -q --tags origin
  echo wip > "$U/wip.txt"
  local out; out=$(DOTFILES_ASSUME=yes "$DF" _first-prompt 2>&1)
  assert_eq "Release v1.1.0 available (cannot update: uncommitted changes)" "$out" "one line, no question"
  assert_contains "$(cat "$DF_STATE/state")" "snooze_until=" "snoozed"
  assert_eq "" "$(DOTFILES_ASSUME=yes "$DF" _first-prompt 2>&1)" "silent until the interval is over"
  assert_eq "$(sha "$U" v1.0.0)" "$(g rev-parse HEAD)" "HEAD unchanged"
}

test_release_creates_annotated_tag() {
  fresh
  echo a > "$PUB/A"; git -C "$PUB" add A; git -C "$PUB" commit -qm "feat: first thing"
  echo b > "$PUB/B"; git -C "$PUB" add B; git -C "$PUB" commit -qm "fix: second thing"
  local out rc
  out=$(DOTFILES_DIR="$PUB" "$DF" release 1.2.0 2>&1); rc=$?
  assert_eq 1 "$rc" "refused while master is not pushed"
  git -C "$PUB" push -q origin master
  assert_status 2 "invalid version" -- env DOTFILES_DIR="$PUB" "$DF" release 1.2
  assert_status 1 "not greater than v1.0.0" -- env DOTFILES_DIR="$PUB" "$DF" release 1.0.0
  out=$(DOTFILES_DIR="$PUB" "$DF" release 1.2.0 2>&1); rc=$?
  assert_eq 0 "$rc" "release exit 0"
  assert_eq tag "$(git -C "$ORIGIN" cat-file -t v1.2.0 2>/dev/null)" "annotated tag pushed"
  local msg; msg=$(git -C "$ORIGIN" tag -l --format='%(contents)' v1.2.0)
  assert_contains "$msg" "feat: first thing" "first subject"
  assert_contains "$msg" "fix: second thing" "second subject"
  assert_not_contains "$msg" "initial" "only commits since the previous tag"
  # gh present but failing: warning only
  mkdir -p "$TMP/gh"; printf '#!/bin/sh\necho "$@" > "%s/gh.args"; exit 1\n' "$TMP" > "$TMP/gh/gh"; chmod +x "$TMP/gh/gh"
  echo c > "$PUB/C"; git -C "$PUB" add C; git -C "$PUB" commit -qm "feat: third"; git -C "$PUB" push -q origin master
  out=$(PATH="$TMP/gh:$PATH" DOTFILES_DIR="$PUB" "$DF" release 1.3.0 2>&1); rc=$?
  assert_eq 0 "$rc" "gh failure is not fatal"
  assert_eq "release create v1.3.0 --notes-from-tag" "$(cat "$TMP/gh.args" 2>/dev/null)" "gh called"
  assert_contains "$out" "⚠" "gh failure warned"
}

run_tests
