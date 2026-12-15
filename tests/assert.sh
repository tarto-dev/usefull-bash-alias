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

# pty_run SCRIPT [WAIT SEND]...: run a bash SCRIPT in a terminal; each time WAIT shows up, type SEND
# (\r = Enter). Prints the transcript, returns the script's status. Needs python3.
pty_run() {
  PTY_BASH=${BASH:-bash} python3 - "$@" <<'PYPTY'
import os, pty, select, sys, time
pid, fd = pty.fork()
if pid == 0:
    os.execvp(os.environ['PTY_BASH'], ['bash', '-c', sys.argv[1]])
out, pos, steps, end = b'', 0, sys.argv[2:], time.time() + 20
while time.time() < end:
    if steps and steps[0].encode() in out[pos:]:
        pos = len(out)
        time.sleep(0.2)  # let the reader set its terminal mode
        os.write(fd, steps[1].replace('\\r', '\r').encode())
        steps = steps[2:]
    if select.select([fd], [], [], 0.1)[0]:
        try:
            d = os.read(fd, 4096)
        except OSError:
            break
        if not d:
            break
        out += d
else:
    os.kill(pid, 9)
sys.stdout.write(out.decode(errors='replace').replace('\r', ''))
sys.stdout.flush()
st = os.waitpid(pid, 0)[1]
sys.exit(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 99)
PYPTY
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
