# Two games, a gunfight from a car: the partner's V (a guest) at the wheel of its car, our V (the host) its passenger; our V leans out and shoots a hostile ganger down, then the partner draws (driver combat) and shoots a second one down; each game shows the other V's seated combat state and its shots from the seated puppet, each hit is decided by the shooter's game, and each ganger ends the same on both games, dead or defeated as vanilla takes it, with the shooter credited
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# vehicle-combat.md, "Shooting from vehicles"; the other side is
# pair-car-gunfight (our car, the partner its passenger). The gangers are
# ours (the host's) both times: our V's shots on them are ours to decide,
# the partner's its game's, applied by ours.
# The car stands parked; the gangers' fire may dent it.
# Each ganger 12 m off where nothing static stands between the car and
# it (`in sight`), and in the open (`npc hostile open`): straight ahead,
# behind the container the car had parked against, the seat's shots all
# ended on the container (2026-12-06).
# To look at: pair-car-gunfight-guest-passenger and -driver (both screens
# at once): the seated V shooting out of the car, its puppet in the same
# seat with the same gun on the other game.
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
# The partner at the wheel of its own car; we see it there.
take_car partner
await_value driver '~' ' seat_front_left ' 30 mounted player "$pid"
# Our V into a passenger seat of our copy of its car; its game seats our
# puppet in its real car.
mark
pmark
cmd vehicle ride
expect "vehicle ride: in player $pid's car, seat seat_(front_right|back_left|back_right)" 10
await_pvalue pseated '~' ' seat_(front_right|back_left|back_right) ' 15 mounted player 1
# ---- our V leans out ----
pause 2 # settle: the seat's entry animation ends before the draw (at 0.7 s the draw left no combat mode, 2026-12-06); no line says it
cmd wheels draw
expect "wheels: draw in seat_[a-z_]+ of vehicle [0-9]+ \(copy of player $pid\): no weapons false, no combat false" 5
# Read as states, each game's own and its view of the other's (test query
# weapons): a V that took its seat in combat with its gun out is in
# its seat's combat already (vanilla's EnteringEvents: drawnWeapon), said
# before the mark (pair-car-gunfight-guest, step4-round1 2026-12-22); and
# a change said before a mark is how a lost message would hide.
await_value mode = 2 10 weapons
await_pvalue pmode = 2 10 weapons player 1
# A ganger hostile to our V: ours to run, our V's shots ours to decide.
cmd npc hostile in sight
expect 'npc hostile: in sight at ' 5
expect 'npc hostile: .* spawning \(true\)' 10
pause 2 # settle: the ganger spawned before its stats are changed
cmd npc hostile open
expect 'npc hostile open: [1-9][0-9]* of [1-9][0-9]* test NPC\(s\) use no cover' 5
# Fighting a V, not "combat target none" (pair-car-gunfight 2026-12-21
# 13:55: a ganger traffic ran down passed it).
expect "npc hostile: combat target (our V|player [0-9]+'s puppet)" 30
$game pilot run tools/pilot/routines/shoot-seated.pilot >"$out/pilot-ours.log" 2>&1 &
shooter=$!
pause 4 # settle: our V's first bursts out of the window before the screenshots (no line says it leans out)
shotpair pair-car-gunfight-guest-passenger
wait "$shooter" || note "our pilot: $(grep -E 'FAIL|WARN' "$out/pilot-ours.log" | tail -2 | tr '\n' ' ')"
# Our shots, from our seated puppet on the partner's game.
expect_partner "bullet: player 1's shot [0-9]+ drawn from its puppet's weapon" 10
pquery pstill mounted player 1
expect_value "$pstill" '~' ' seat_(front_right|back_left|back_right) '
# Its end, dead or defeated as vanilla takes it (a ganger may go down
# defeated, 2026-12-06): our V's on both games.
expect 'npcs: [0-9]+ (died \(killer:|lies defeated \(by) player 1\)' 40
end=$(since | grep -oE 'npcs: [0-9]+ (died \(killer:|lies defeated \(by) player 1\)' | tail -1)
npc=$(echo "$end" | grep -oE '^npcs: [0-9]+' | grep -oE '[0-9]+$')
note "our V's ganger: $end"
if [[ $end == *died* ]]; then
  expect_partner "npcs: proxy $npc died" 10
  reject_partner "npcs: proxy $npc died, our kill"
else
  expect_partner "npcs: proxy $npc lies defeated, as on its owner.s game" 10
fi
cmd npc hostile clear
# ---- the partner at the wheel draws (driver combat) ----
mark
pmark
pcmd wheels draw
expect_partner 'wheels: draw in seat_front_left of vehicle [0-9]+ ' 5
# Its driver combat as a state (above): in it already when its V took the
# wheel in combat with its gun out. None: what the seat's draw read, as
# asked and 3 s on, says why (Wheels.reds DrawState).
pmode=''
for _ in $(seq 1 20); do
  pquery pmode weapons
  [ "$pmode" != 1 ] || break
  sleep 0.5
done
[ "$pmode" = 1 ] || fail "no driver combat on the partner within 10 s of its draw (mode ${pmode:-none}): $(psince | grep -E 'wheels: draw (asked|3 s on)' | sed 's/.*wheels: //' | tr '\n' '|' | cut -c1-700)"
await_value hmode = 1 10 weapons player "$pid"
# A ganger hostile to the puppets: on the partner's game its copy fights
# the partner's own V, the one its pilot shoots at.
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
shotpair pair-car-gunfight-guest-driver
wait "$shooter" || note "the partner's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-partner.log" | tail -2 | tr '\n' ' ')"
# Its shots, from its seated puppet here; its hits, its game's to decide.
expect "bullet: player $pid's shot [0-9]+ drawn from its puppet's weapon" 10
expect_partner 'combat: hit on proxy [0-9]+ for [0-9.]+, for the host' 5
expect "outcomes: npc [0-9]+ took player $pid's strike" 10
query seat_now mounted player "$pid"
expect_value "$seat_now" '~' ' seat_front_left '
# Its end, dead or defeated as vanilla takes it (a ganger may go down
# defeated, 2026-12-06): the partner's on both games.
expect "npcs: [0-9]+ (died \(killer:|lies defeated \(by) player $pid\)" 40
end=$(since | grep -oE "npcs: [0-9]+ (died \(killer:|lies defeated \(by) player $pid\)" | tail -1)
npc=$(echo "$end" | grep -oE '^npcs: [0-9]+' | grep -oE '[0-9]+$')
note "the partner's ganger: $end"
if [[ $end == *died* ]]; then
  expect_partner "npcs: proxy $npc died(, our kill| on the host too \(killer: player $pid\))" 10
else
  expect_partner "npcs: proxy $npc lies defeated, as on its owner.s game" 10
fi
# Out: our V off its seat, the gangers gone (the partner leaves the wheel
# at its next test reset).
cmd npc hostile clear
cmd vehicle unride
expect 'vehicle ride: out' 10
cmd god off
pcmd god off
cmd police on
pcmd police on
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
