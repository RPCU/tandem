# Two games, a recording: what the game's own scanner does to a driver, alone in its car and with the partner's V beside it (time slowed or not, how fast the car goes on each game before, during and after the scan)
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# time.md, "The scanner's slow time is a bubble too". Nothing is judged but
# the staging: it answers in notes ("ANSWER ...") and in the ride records of
# both games (recordings/ride-*.csv, the engine's dilation on each frame).
# An enemy stands in sight: the scanner slows time only for one it can see.
# To look at: pair-driver-scan (both screens), the car while its driver scans.
allow_fallback "hit shown by twitch"
# metres A B: between two places "x y z".
metres() { awk -v a="$1" -v b="$2" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.1f", sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2) }'; }
enemy() {
  # Hostile to our V too: here it is the one who scans ("puppets" is neutral
  # to it: the pilot found no hostile, 2026-12-24).
  cmd npc hostile in sight
  expect 'npc hostile: .* spawning \(true\)' 10
  pause 2 # settle: the ganger stands
}
slowed() { since | sed -nE 's/.*test query: scan = scanner on, .*, slowed (true|false),.*/\1/p' | sort -u | paste -sd' '; }
# drive NAME: on the throttle, the scanner held 5 s on the way: how far the
# car goes in about a second of it, on our game and on the partner's.
scans=0
drive() {
  local name=$1 driver before='' after='' pbefore='' pafter=''
  enemy
  mark
  pmark
  $game pilot run tools/pilot/routines/car-throttle-scan.pilot >"$out/pilot-$name.log" 2>&1 &
  driver=$!
  expect 'test query: scan = scanner on, ' 20
  scans=$((scans + 1))
  query before car player 1
  pquery pbefore car player 1
  pause 1 # measure: the way the car makes in a second of the scan
  query after car player 1
  pquery pafter car player 1
  shotpair "pair-driver-scan-$name"
  wait "$driver" || fail "our pilot: $(grep -E 'FAIL|WARN' "$out/pilot-$name.log" | tail -2 | tr '\n' ' ')"
  note "ANSWER $name: time slowed $(slowed); in 1 to 2 s of the scan the car went $(metres "$before" "$after") m on our game, $(metres "$pbefore" "$pafter") m on the partner's; $(since | grep -oE 'time: our abilities 8 \(world speed [0-9.]+\)' | tail -1)"
  cmd npc hostile clear
}
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
cmd god on
pcmd god on
cmd police off
expect 'police: off for the test' 5
# Straight for 300 m ahead (fixtures.txt): both drives stay on the road.
at jumps-street
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
# ---- alone at the wheel, the car standing ----
enemy
mark
$game pilot run tools/pilot/routines/driver-scan.pilot >"$out/pilot-standing.log" 2>&1 ||
  fail "our pilot: $(grep -E 'FAIL|WARN' "$out/pilot-standing.log" | tail -2 | tr '\n' ' ')"
expect 'test query: scan = scanner on, ' 5
scans=$((scans + 1))
note "ANSWER alone, standing: time slowed $(slowed)"
cmd npc hostile clear
# ---- alone, on the way ----
drive alone
# ---- the partner aboard, on the way, both games recorded ----
pcmd vehicle ride
await_value seated '~' ' seat_(front_right|back_left|back_right) ' 15 mounted player "$pid"
pause 2 # settle: the seat's entry animation ends (no line says it)
await_pvalue pworld = running 15 world
mark
pmark
cmd vehicle ride record 25
expect 'vehicle ride record: 25(\.0+)? s, started' 5
pcmd vehicle ride record 25
expect_partner 'vehicle ride record: 25(\.0+)? s, started' 5
drive aboard
cmd god off
pcmd god off
happened "$scans" 'scans at the wheel'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
