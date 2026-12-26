# Two games: our V (the host) drives, the partner's V beside it scans and quickhacks from its seat with the game's own keys and panel: an enemy and a car with ours standing, an enemy with it driving off; its slow motion ours too, our ride never the target, the hacks ours to run; then its seat's gun still works, out of the car it scans and hacks as on foot, and back in with the scanner on
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# vehicle-combat.md, "Quickhacks from the passenger's seat". The partner's V
# needs a cyberdeck with a program its RAM can pay (`test query scan` says
# the panel, `hacks: our upload` the upload).
# To look at: pair-seat-hacks-seated (the partner's hint bar, a key drawn
# before "Scan and quickhack"); pair-seat-hacks-npc and -moving (both screens): the panel over
# the enemy on the partner's, the enemy hacked and our street at its own
# speed on ours.
allow_fallback "hit shown by twitch"
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
cmd god on
pcmd god on
cmd police off
expect 'police: off for the test' 5
pcmd police off
expect_partner 'police: off for the test' 5
pcmd test give Items.Preset_Lexington_Default
expect_partner 'test give: Items.Preset_Lexington_Default given \(.*\), drawn' 10
# A passenger's car hacks need the perk the driver's do.
pcmd test perk Intelligence_Right_Milestone_1
expect_partner 'test perk: Intelligence_Right_Milestone_1 at level [1-9]' 10
# (2026-12-24) SEAT_AT: a fixture to begin at (the partner 7 m off),
# away from a car left against a shop front by an earlier drive
if [ -n "${SEAT_AT:-}" ]; then
  at "$SEAT_AT"
  pat "$(spot "$SEAT_AT" | awk '{ print $1 + 7, $2, $3, $4 }')"
fi
take_car
query ride position # (the car's own heading while V has just sat down; later V's yaw is its look: 90 degrees off, 2026-12-26)
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
mark
pmark
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_(front_right|back_left|back_right)" 10
expect_partner 'seat hacks: our V rides with player 1: the ride is no target' 10
await_value seated '~' ' seat_(front_right|back_left|back_right) ' 15 mounted player "$pid"
pause 2 # settle: the seat's entry animation ends (no line says it)
await_pvalue pworld = running 15 world
# (Seated, nothing scanned yet: the hint bar's "Scan and quickhack", #1437.)
pause 1.5 # settle: the hint bar drawn
pshot pair-seat-hacks-seated
# The panel open on a target at full speed, whatever it is; then the seat
# kept (accepting with no panel open leaves the car). The world slowed too,
# unless SLOWED ($2) says otherwise.
panel_open() {
  expect_partner "test query: scan = scanner on, target $1, panel open, slowed ${2:-true}, rides true" 5
  pquery pseat_now mounted player 1
  expect_value "$pseat_now" '~' ' seat_front_left '
  reject_partner '\(our ride\)'
  reject_partner 'seat hacks: our V rides with nobody'
}
# ganger RANGE: one enemy that many metres ahead, a little to the side,
# standing there: one that walked was beside the view, not under it
# (2026-12-24), and out of the picture.
ganger() {
  cmd npc hostile clear
  mark
  cmd npc hostile puppets standing "$1"
  expect 'npc hostile: in sight at ' 5
  expect 'npc hostile: .* spawning \(true\)' 10
  expect 'npc hostile: told to hold its position: true' 10
  pause 2 # settle: the ganger's proxy stands on the partner's game
}
# scanning LOG: the pilot's scanner has its target, the panel is up.
scanning() {
  for _ in $(seq 1 80); do
    grep -q 'SCANNING' "$1" && return 0
    kill -0 "$hacker" 2>/dev/null || return 0
    sleep 0.25
  done
}
# ---- an enemy, the car standing ----
hacks=0 # begun from the seat on the partner's game
ganger 12
mark
pmark
pgame pilot run tools/pilot/routines/seat-hack-npc.pilot >"$out/pilot-npc.log" 2>&1 &
hacker=$!
scanning "$out/pilot-npc.log"
shotpair pair-seat-hacks-npc
wait "$hacker" || fail "the partner's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-npc.log" | tail -2 | tr '\n' ' ')"
panel_open 'npc [0-9]+ [0-9.]+ m'
expect_partner 'hacks: our upload of .* on proxy [0-9]+ sent to the host' 10
hacks=$((hacks + 1))
expect "hacks: player $pid uploads .* on npc [0-9]+" 10
expect "hacks: player $pid's upload of .* done" 30
# ---- a car, ours standing ----
# Before the drive: after it our car stands wherever the road took it, the
# nearest vehicle beside or behind it (a car 12.6 m off under the dashboard's
# edge, a bike 37 m off with our car thrown: 21:03 and 21:25, 2026-12-24). A
# parked car of our street, put in sight 20 m ahead.
cmd npc hostile clear
# (On the road, along our own car's heading: the point an enemy is in sight at
# may be beside it, and the nearest car ahead was then one driving off, 37 m
# away: 00:59, 2026-12-25.)
where=$(awk -v c="$ride" 'BEGIN { split(c, p, " "); a = p[4] * atan2(1, 1) / 45; printf "%.2f %.2f %.2f", p[1] - 18 * sin(a), p[2] + 18 * cos(a), p[3] + 0.3 }')
mark
cmd street park 150 "$where"
expect 'street park: car [0-9]+ .*: put there' 5
from=$(since | grep -oE 'street park: car .* from [-0-9.]+ [-0-9.]+ [-0-9.]+ to' | tail -1 | grep -oE '[-0-9.]+ [-0-9.]+ [-0-9.]+ to$' | sed 's/ to$//')
pause 3 # settle: its copy stands there on the partner's game
pmark
pgame pilot run tools/pilot/routines/seat-hack-car.pilot >"$out/pilot-car.log" 2>&1 ||
  fail "the partner's pilot, a car ahead of its seat: $(grep -E 'FAIL|WARN' "$out/pilot-car.log" | tail -2 | tr '\n' ' ')"
# (The game slows the world only while an enemy, a sensor or a vehicle in use
# is in view, on foot too: not for a parked car. 22:12, 2026-12-24: the panel
# open on it, hacked, at full speed.)
panel_open '[A-Za-z]+ [0-9]+ [0-9.]+ m' '(true|false)'
expect_partner 'hacks: our car hack [0-2] on shared vehicle [0-9]+ said to the others' 10
expect "hacks: player $pid hacked vehicle [0-9]+: .*applied \\(we run it\\)" 10
hacks=$((hacks + 1))
# Out of our way again (a hacked one may have driven off by itself).
cmd street park 60 "$from"
# ---- an enemy, the car driving off ----
# Farther off, and the car off as the scanner is held: at full throttle it
# passes 40 m in 4 to 5 s, after the program is accepted.
ganger 40
mark
pmark
pgame pilot run tools/pilot/routines/seat-hack-npc.pilot >"$out/pilot-moving.log" 2>&1 &
hacker=$!
for _ in $(seq 1 60); do
  grep -q 'ok: hold lb' "$out/pilot-moving.log" && break
  kill -0 "$hacker" 2>/dev/null || break
  sleep 0.25
done
$game pilot run tools/pilot/routines/car-throttle.pilot >"$out/pilot-throttle.log" 2>&1 &
driver=$!
scanning "$out/pilot-moving.log"
shotpair pair-seat-hacks-moving
wait "$hacker" || fail "the partner's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-moving.log" | tail -2 | tr '\n' ' ')"
panel_open 'npc [0-9]+ [0-9.]+ m'
expect_partner 'hacks: our upload of .* on proxy [0-9]+ sent to the host' 10
hacks=$((hacks + 1))
expect "hacks: player $pid uploads .* on npc [0-9]+" 10
wait "$driver" || note "our pilot: $(grep -E 'FAIL|WARN' "$out/pilot-throttle.log" | tail -2 | tr '\n' ' ')"
# Its scan slows our world, the car we drive with it, and lets go of it.
expect 'time: our V slowed to 0\.0[0-9]*, our world with it .in another V.s bubble, a scanner.s.' 5
expect 'time: our V back to its own speed after [0-9]' 10
cmd npc hostile clear
# ---- the seat's gun after the scanner ----
pcmd wheels draw
await_pvalue pmode = 2 10 weapons
await_value hmode = 2 10 weapons player "$pid"
# ---- on foot again: the scanner is the game's own ----
pmark
pcmd vehicle unride
expect_partner 'seat hacks: our V rides with nobody' 30
ganger 12
pmark
pgame pilot run tools/pilot/routines/seat-hack-npc.pilot >"$out/pilot-foot.log" 2>&1 ||
  fail "the partner's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-foot.log" | tail -2 | tr '\n' ' ')"
expect_partner 'test query: scan = scanner on, target npc [0-9]+ [0-9.]+ m, panel open, slowed true, rides false' 5
expect_partner 'hacks: our upload of .* on proxy [0-9]+ sent to the host' 10
# ---- into the seat with the scanner on: it goes on there ----
pmark
pgame pilot run tools/pilot/routines/seat-hack-board.pilot >"$out/pilot-board.log" 2>&1 ||
  fail "the partner's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-board.log" | tail -2 | tr '\n' ' ')"
expect_partner 'test query: scan = scanner on, .*, slowed true, rides false' 5
expect_partner 'test query: scan = scanner (on|off), .*, rides true' 5
pcmd vehicle unride
cmd npc hostile clear
cmd god off
pcmd god off
happened "$hacks" 'quickhacks begun from the seat'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
