# Minimal assertion helpers (bash 3.2 compatible). Source from test files.
# Messages are asserted in English, whatever the host locale.
export DOTFILES_LANG=en
T_PASS=0
T_FAIL=0

_t_fail() { T_FAIL=$((T_FAIL + 1)); printf 'FAIL: %s\n' "$1" >&2; [ -n "${2:-}" ] && printf '%s\n' "$2" >&2; return 0; }
_t_pass() { T_PASS=$((T_PASS + 1)); }

assert_eq() { # EXPECTED ACTUAL MSG
  if [ "$1" = "$2" ]; then _t_pass; else _t_fail "$3" "  expected: [$1]
  actual:   [$2]"; fi
}
assert_contains() { # HAYSTACK NEEDLE MSG
  case "$1" in *"$2"*) _t_pass ;; *) _t_fail "$3" "  [$1] does not contain [$2]" ;; esac
}
assert_not_contains() {
  case "$1" in *"$2"*) _t_fail "$3" "  [$1] contains [$2]" ;; *) _t_pass ;; esac
}
assert_status() { # EXPECTED_CODE MSG -- cmd args...
  local expected=$1 msg=$2 actual
  shift 3
  "$@" >/dev/null 2>&1
  actual=$?
  assert_eq "$expected" "$actual" "$msg"
}
assert_file_mode() { # MODE PATH
  local mode
  mode=$(stat -c %a "$2" 2>/dev/null || stat -f %Lp "$2" 2>/dev/null)
  assert_eq "$1" "$mode" "mode of $2"
}

# Run every function named test_* defined in the sourcing file, then summarise.
run_tests() {
  local t
  for t in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do
    "$t"
  done
  printf '%s: %d passed, %d failed\n' "$(basename "$0")" "$T_PASS" "$T_FAIL"
  [ "$T_FAIL" -eq 0 ]
}
