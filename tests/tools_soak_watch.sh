#!/usr/bin/env bash
# tools/soak-watch.py on logs of a few lines, each fault as the games wrote
# it on 2026-12-23 and 24, and what must stay quiet.
set -euo pipefail
cd "$(dirname "$0")/.."
at() { echo "[2026-01-01 00:$1.000] [info    ] [   320] [tandem] $2"; }
counts() { at "$1" "record watch, Items.Preset_Pulsar_Neon: strong $2 weak 3, <TDBID:6984430E:1A>: strong 18 weak 6"; }
foot() {
  at 01:00 "[script] player $1: seated in seat_front_left of player $1's car"
  at 02:00 "[script] player $1: on foot"
}
cars() { # TIME ROW...
  local t=$1 row
  shift
  at "$t" '[script] street list: our V at 0 0 0'
  for row in "$@"; do at "$t" "[script] street list: $row"; done
  at "$t" "[script] street list: $# vehicle(s), $# with a body"
}
want() { # NAME STATUS LINE: the log on standard input
  local got status=0
  got=$(tools/soak-watch.py -) || status=$?
  if [ "$status" != "$2" ] || ! grep -qE -- "$3" <<<"$got"; then
    echo "tools_soak_watch: $1: status $status (want $2), no '$3' in:"
    echo "$got"
    exit 1
  fi
}
{ counts 01:00 4 && counts 01:01 2255047960 && counts 01:02 1; } | want 'a count of freed memory' 1 '^FAIL records: 1 bad line\(s\) of 3, the first 00:01:01: Items.Preset_Pulsar_Neon strong 2255047960'
{ counts 01:00 4 && counts 01:01 0; } | want 'no reference left' 1 '^FAIL records: '
{ counts 01:00 2 && counts 01:01 20 && counts 01:02 5; } | want 'counts under fire' 0 '^ok   records: 3 line'
{ foot 3 && at 02:09 'player 3: nothing'; } | want 'no controller' 1 '^FAIL controller: 1 of 1 .*player 3 00:02:00'
{ foot 3 && at 02:02 '[script] player 3: on foot again, movement controller back (true)' && at 02:09 x; } | want 'the controller back' 0 '^ok   controller: 1 time'
{ foot 3 && at 02:01 "[script] player 3: seated in seat_front_right of player 1's car" && at 02:09 x; } | want 'in another seat' 0 '^ok   controller: '
{ foot 3 && at 02:01 'player 3 left' && at 02:09 x; } | want 'gone' 0 '^ok   controller: '
{ at 01:00 '[script] player 2: on foot' && at 01:09 x; } | want 'on foot from the start' 0 '^--   controller: 0'
proxy='11 proxy Vehicle.x default at 10 20 5.0 yaw 0 wreck 0 detached 0 seats 1 dents 0.5 parts 0' own='own Vehicle.x at 10.1 20 6.0 unshared' far='own Vehicle.x at 14 20 5.0 unshared'
{ cars 01:00 "$proxy" "$own" && cars 01:05 "$proxy" "$own"; } | want 'a car twice' 1 '^FAIL doubles: Vehicle.x twice \(11 proxy and own\) .*; 1 car\(s\) so, in 1 of 2 list\(s\); wreck 0 seats 1 dents 0.5 parts 0 \('
{ cars 01:00 "$proxy" "$own" && cars 01:05 "$proxy"; } | want 'on its way out' 0 '^ok   doubles: 2 car list'
{ cars 01:00 "$proxy" "$far" && cars 01:05 "$proxy" "$far"; } | want 'two alike side by side' 0 '^ok   doubles: '
{ at 01:00 x && at 02:00 'perf: slow tick 141.50 ms, slowest section npcs 90.00 ms; npc parts: none; sampled 1; 2 slow tick(s) not logged before'; } | want 'slow ticks' 0 'slow ticks: 1 in 1.0 min, 1.00 a minute, the longest 141.5 ms \(2 more'
echo "tools_soak_watch: all passed"
