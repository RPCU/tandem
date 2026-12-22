# Two games, a gunfight from a car: our V (the host) at the wheel of its car, the partner's V its passenger; the passenger leans out and shoots a hostile ganger down, then the driver draws (driver combat) and shoots a second one down; each game shows the other V's seated combat state and its shots from the seated puppet, each hit is decided by the shooter's game, and each ganger ends the same on both games, dead or defeated as vanilla takes it, with the shooter credited
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# needs two games
# vehicle-combat.md, "Shooting from vehicles": a seated V fights with its
# own weapons (`Shot` from its puppet, its hits its own game's);
# `VehicleCombat` says its state (mode 2 a passenger, 1 the driver; the
# lines `wheels: our weapons in vehicle …` and, on the other game, `wheels:
# player P's weapons in vehicle …`). The other side is
# pair-car-gunfight-guest (the partner's car, our V its passenger).
# The car stands parked; the gangers' fire may dent it.
# Each ganger 12 m off where nothing static stands between the car and
# it (`in sight`), and in the open (`npc hostile open`): straight ahead,
# behind the container the car had parked against, the seat's shots all
# ended on the container (2026-12-06).
# To look at: pair-car-gunfight-passenger and -driver (both screens at
# once): the seated V shooting out of the car, its puppet in the same seat
# with the same gun on the other game.
allow_fallback "hit shown by twitch"
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
cmd god on
pcmd god on
# The police kept away on both games (the quests' switch): the street
# shooting drew NCPD into the fight, its officers by the car, the ganger
# not our V's kill (pair-car-gunfight-guest, 2026-12-06).
cmd police off
expect 'police: off for the test' 5
pcmd police off
expect_partner 'police: off for the test' 5
# A pistol in each V's hands before the seats: the seat's draw takes the
# last used weapon (a save's melee weapon draws nothing in a car).
cmd test give Items.Preset_Lexington_Default
expect 'test give: Items.Preset_Lexington_Default given \(.*\), drawn' 10
pcmd test give Items.Preset_Lexington_Default
expect_partner 'test give: Items.Preset_Lexington_Default given \(.*\), drawn' 10
# Our V at the wheel of its own car; the partner sees it there.
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
# The partner into a passenger seat of its copy of our car; ours seats its
# puppet in our real car.
mark
pmark
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_(front_right|back_left|back_right)" 10
await_value seated '~' ' seat_(front_right|back_left|back_right) ' 15 mounted player "$pid"
# ---- the passenger leans out ----
pause 2 # settle: the seat's entry animation ends before the draw (at 0.7 s the draw left no combat mode, 2026-12-06); no line says it
# Its world running: the partner's tick stood still 4.7 s after its seat,
# the draw ran from the frame 2.6 s into it and never leaned out
# (2026-12-21, `command (world paused): wheels draw`).
await_pvalue pworld = running 15 world
pcmd wheels draw
expect_partner 'wheels: draw in seat_[a-z_]+ of vehicle [0-9]+ \(copy of player 1\): no weapons false, no combat false' 5
# Read as states, each game's own and its view of the other's (test query
# weapons): a V that took its seat in combat with its gun out is in
# its seat's combat already (vanilla's EnteringEvents: drawnWeapon), said
# before the mark (pair-car-gunfight-guest, step4-round1 2026-12-22); and
# a change said before a mark is how a lost message would hide.
await_pvalue pmode = 2 10 weapons
await_value hmode = 2 10 weapons player "$pid"
# A ganger hostile to the puppets: on the partner's game its copy fights
# the partner's own V, the one the pilot shoots at.
cmd npc hostile puppets in sight
expect 'npc hostile: in sight at ' 5
expect 'npc hostile: .* spawning \(true\)' 10
pause 2 # settle: the ganger spawned before its stats are changed
cmd npc hostile open
expect 'npc hostile open: [1-9][0-9]* of [1-9][0-9]* test NPC\(s\) use no cover' 5
expect "npc hostile: combat target player [0-9]+'s puppet" 30
pgame pilot run tools/pilot/routines/shoot-seated.pilot >"$out/pilot-partner.log" 2>&1 &
shooter=$!
pause 4 # settle: the partner's first bursts out of the window before the screenshots (no line says it leans out)
shotpair pair-car-gunfight-passenger
wait "$shooter" || note "the partner's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-partner.log" | tail -2 | tr '\n' ' ')"
# Its shots, from its seated puppet here; its hits, its game's to decide.
expect "bullet: player $pid's shot [0-9]+ drawn from its puppet's weapon" 10
expect_partner 'combat: hit on proxy [0-9]+ for [0-9.]+, for the host' 5
expect "outcomes: npc [0-9]+ took player $pid's strike" 10
query seat_now mounted player "$pid"
expect_value "$seat_now" '~' ' seat_(front_right|back_left|back_right) '
# Its end, dead or defeated as vanilla takes it (a ganger may go down
# defeated, 2026-12-06): the partner's on both games.
expect "npcs: [0-9]+ (died \(killer:|lies defeated \(by) player $pid\)" 40
end=$(since | grep -oE "npcs: [0-9]+ (died \(killer:|lies defeated \(by) player $pid\)" | tail -1)
npc=$(echo "$end" | grep -oE '^npcs: [0-9]+' | grep -oE '[0-9]+$')
note "the passenger's ganger: $end"
if [[ $end == *died* ]]; then
  expect_partner "npcs: proxy $npc died(, our kill| on the host too \(killer: player $pid\))" 10
else
  expect_partner "npcs: proxy $npc lies defeated, as on its owner.s game" 10
fi
cmd npc hostile clear
# ---- the driver draws (driver combat) ----
mark
pmark
cmd wheels draw
expect 'wheels: draw in seat_front_left of vehicle [0-9]+ ' 5
await_value mode = 1 10 weapons
await_pvalue pmode = 1 10 weapons player 1
# A ganger hostile to our V: ours to run, our V's shots ours to decide.
# Its spot in sight may be on the street, where traffic can run it down
# before the pilot starts: it was bumped, ragdolled and dead 4 s after it
# spawned (no killer), and "combat target none" had passed the old
# pattern, so the pilot found no hostile (2026-12-21 13:55). Then another
# one, 3 at most.
driver_ganger=''
for try in 1 2 3; do
  mark
  cmd npc hostile in sight
  expect 'npc hostile: in sight at ' 5
  expect 'npc hostile: .* spawning \(true\)' 10
  pause 2 # settle: the ganger spawned before its stats are changed
  cmd npc hostile open
  expect 'npc hostile open: [1-9][0-9]* of [1-9][0-9]* test NPC\(s\) use no cover' 5
  expect "npc hostile: combat target (our V|player [0-9]+'s puppet)" 30
  if ! since | has -E 'npcs: [0-9]+ (died|lies defeated)'; then
    driver_ganger=1
    break
  fi
  note "the driver's ganger ($try) is down before the pilot: $(since | grep -oE 'npcs: [0-9]+ (died|lies defeated)[^,]*' | tail -1)"
  cmd npc hostile clear
done
[ -n "$driver_ganger" ] || fail "the driver's ganger was down before the pilot 3 times"
$game pilot run tools/pilot/routines/shoot-seated.pilot >"$out/pilot-ours.log" 2>&1 &
shooter=$!
pause 4 # settle: our V's first bursts out of the window before the screenshots (no line says it leans out)
shotpair pair-car-gunfight-driver
wait "$shooter" || note "our pilot: $(grep -E 'FAIL|WARN' "$out/pilot-ours.log" | tail -2 | tr '\n' ' ')"
# Our shots, from our seated puppet on the partner's game.
expect_partner "bullet: player 1's shot [0-9]+ drawn from its puppet's weapon" 10
pquery pstill mounted player 1
expect_value "$pstill" '~' ' seat_front_left '
# Its end, dead or defeated as vanilla takes it (a ganger may go down
# defeated, 2026-12-06): our V's on both games.
expect 'npcs: [0-9]+ (died \(killer:|lies defeated \(by) player 1\)' 40
end=$(since | grep -oE 'npcs: [0-9]+ (died \(killer:|lies defeated \(by) player 1\)' | tail -1)
npc=$(echo "$end" | grep -oE '^npcs: [0-9]+' | grep -oE '[0-9]+$')
note "the driver's ganger: $end"
if [[ $end == *died* ]]; then
  expect_partner "npcs: proxy $npc died" 10
  reject_partner "npcs: proxy $npc died, our kill"
else
  expect_partner "npcs: proxy $npc lies defeated, as on its owner.s game" 10
fi
# Out: the partner off its seat, the gangers gone (our V leaves the wheel at
# the next test reset).
cmd npc hostile clear
pcmd vehicle unride
expect_partner 'vehicle ride: out' 10
cmd god off
pcmd god off
cmd police on
pcmd police on
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
