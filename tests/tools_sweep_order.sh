#!/usr/bin/env bash
# tools/sweep-order.py: the two games' ones first, the likely failures of a
# role together, what never fails after them, and no name lost.
set -euo pipefail
cd "$(dirname "$0")/.."
box=$(mktemp -d)
trap 'rm -rf "$box"' EXIT
{
  for _ in 1 2 3 4; do
    printf 'often\tFAIL\t60\tmissing\tx\ty\nsteady\tPASS\t20\tpass\t\t\npair-steady\tPASS\t60\tpass\t\t\n'
    printf 'other-role\tPASS\t20\tpass\t\t\n'
  done
  printf 'some\tFAIL\t60\tmissing\tx\ty\nsome\tPASS\t60\tpass\t\t\n'
  printf 'steady\tFAIL\t1\tlaunch\tx\ty\n' # (the game did not start: no word on it)
} >"$box/results.txt"
got=$(printf '%s\t%s\n' other-role join steady host some host often host pair-new 'two games, host' pair-steady 'two games, host' final 'last, host' |
  python3 tools/sweep-order.py "$box/results.txt" | cut -f1 | tr '\n' ' ')
want='pair-new often some pair-steady steady other-role final '
[ "$got" = "$want" ] || {
  echo "tools_sweep_order: $got(want $want)"
  exit 1
}
# The role the game runs as first, in its part of the sweep; the rest as it was.
got=$(printf '%s\t%s\n' one host two 'host link=ask' three join four 'two games, host' five 'two games, join' six 'last, join' |
  python3 tools/sweep-order.py --running join | cut -f1 | tr '\n' ' ')
[ "$got" = 'three one two five four six ' ] || {
  echo "tools_sweep_order: --running join: $got"
  exit 1
}
got=$(printf '%s\t%s\n' one host two 'host link=ask' three join | python3 tools/sweep-order.py --running host,link=ask | cut -f1 | tr '\n' ' ')
[ "$got" = 'two one three ' ] || {
  echo "tools_sweep_order: --running host,link=ask: $got"
  exit 1
}
echo "tools_sweep_order: passed"
