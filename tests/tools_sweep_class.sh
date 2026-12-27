#!/usr/bin/env bash
# tools/sweep.sh's classify: a game or a partner that is not in its test state,
# or whose world stands still after its reset, is class `reset` (the sweep
# stops it, the next scenario starts it).
set -euo pipefail
cd "$(dirname "$0")/.."
box=$(mktemp -d)
trap 'rm -rf "$box"' EXIT
sed -n '/^classify() {$/,/^}$/p' tools/sweep.sh >"$box/classify.sh"
# shellcheck disable=SC2329 # (classify calls it)
is_by_hand() { return 1; }
# shellcheck source=/dev/null
. "$box/classify.sh"
check() { # WANT LINE
  printf '  FAIL: %s\n  FAILED (21 s)\n' "$2" >"$box/log"
  local got
  got=$(classify 1 "$box/log" '' ok some-scenario)
  [ "$got" = "$1" ] || {
    echo "tools_sweep_class: '$2' is $got (want $1)"
    exit 1
  }
}
check reset 'the game is not in its test state'
check reset "the game's world stands still after its test reset (world running, sim time 1.0 s then 1.0 s a second later): an earlier scenario left it so"
check reset "the partner game's world stands still after its test reset (world running, sim time 1.0 s then 1.0 s a second later): an earlier scenario left it so"
check recording 'replay: recordings/npcs.rec is of another build: 40 of 40 NpcSpawn not readable; record it anew with scenario npcs-host'
check other 'the host stands somewhere else'
echo "tools_sweep_class: passed"
