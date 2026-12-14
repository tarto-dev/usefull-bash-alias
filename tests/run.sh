#!/usr/bin/env bash
# Run every tests/test_*.sh with the current interpreter; non-zero if any fails.
here=$(cd "$(dirname "$0")" && pwd)
rc=0
for f in "$here"/test_*.sh; do
  "${BASH:-bash}" "$f" || rc=1
done
[ "$rc" -eq 0 ] && echo "ALL PASS" || echo "FAILURES" >&2
exit $rc
