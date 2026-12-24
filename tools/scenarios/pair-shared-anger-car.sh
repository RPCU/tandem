# Two games, the partner's V a passenger in our V's moving car: a gang our V provokes from the wheel is hostile to the partner too, on the partner's game
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# npcs.md, "Whom a provoked gang fights": a passenger is beside the V that
# did it, wherever the gang stands. The word read on the partner's game while
# the car moves (gunfight4 90, 2026-12-24, could not tell: its passenger had
# stopped looking before the deed).
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
cmd god on
pcmd god on
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_(front_right|back_left|back_right)" 10
await_value seated '~' ' seat_(front_right|back_left|back_right) ' 15 mounted player "$pid"
await_pvalue pworld = running 15 world
mark
pmark
# A 6th Street hooligan: neutral to both Vs at the test field (pair-aggro).
cmd npc spawn 1 Character.rcr_sixthstreet_hooligan_melee1_knife_wa
expect 'npc spawn: 1 gangers ahead' 5
await_report 10 'npc attitude: target npc [1-9][0-9]* Character\.rcr_sixthstreet_hooligan_melee1_knife_wa ' npc attitude target
npc=$(since | sed -nE 's/.*npc attitude: target npc ([0-9]+) Character\.rcr_sixthstreet_hooligan_melee1_knife_wa .*/\1/p' | tail -1)
[ -n "$npc" ] && [ "$npc" != 0 ] || fail "the hooligan is not among the NPCs we run"
pause 2 # settle: its proxy on the partner's game (no line names it there)
mkdir -p "$out"
$game pilot run tools/pilot/routines/car-throttle.pilot >"$out/pilot-drive.log" 2>&1 &
driver=$!
pause 1 # settle: the car on its way before the deed (time-based)
cmd npc attitude provoke "$npc"
expect "npc attitude: our npc $npc provoked by our V: 2 \(turned true\)" 5
expect 'anger: .* turns on player [0-9]+ too, close to the fight' 8
expect_partner "attitudes: proxy $npc to our V 2 \(its owner's word\)" 5
wait "$driver" || note "the drive: $(tail -1 "$out/pilot-drive.log")"
cmd npc spawn clear
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
