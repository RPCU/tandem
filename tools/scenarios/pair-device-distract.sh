# Two games: our V (the host) distracts a vending machine with NPCs of both games near it; it glitches on both, the partner's copy plays our hack (marked "Hacked by" there), each game's own investigator (one per investigation spot, as vanilla) walks over, seen on both screens, and it ends on both at once
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# devices.md, "A device's quickhack, on every copy": the host's hack, the
# partner's copy playing it from our puppet for its stimulus there; the
# other side is pair-device-distract-guest.
# Where: DEVICES_AT (a fixture or "X Y Z" by a vending machine with an
# investigation point), else h10, by its landing's machine (-1394.38
# 1278.22 123.06), where each game's investigators came (research §13.205).
# Not find_spot: the street machine it took (2d1bae5c116cdae7 at -1362.33
# 1273.51 35.70, no investigation point) gave no NPC of either game a
# reaction at all (no stim target, 2026-12-21).
# To look at: the machine glitching on both screens at once; the gangers
# of both crowds turning to it, one of each walking to it, on both; the partner's minimap
# mark in our colour; the glitch ending on both together.
ensure host
at "${DEVICES_AT:-h10}"
partner_join
cmd device near vending
expect 'devices: nearest vending [0-9a-f]+ [A-Za-z]+ at ' 10
device=$(since | grep -oE 'nearest vending [0-9a-f]+' | tail -1 | cut -d' ' -f3)
note "the machine: $device"
query place device "$device" where
expect_value "$place" '~' '^-?[0-9.]+ -?[0-9.]+ -?[0-9.]+$'
# Somewhere to walk to: the stimulus's investigation points (the
# investigator's walk ends there, research §13.205); its workspots, noted.
query spots device "$device" spots
note "the machine's investigation: $spots"
expect_value "$spots" '~' ' [1-9][0-9]* point'
# The partner beside our V (1 m off), whose nearest machine this is: 4 m
# east of the machine, another one of its row was nearer (1.2 m,
# 2026-12-20).
query first position
read -r fx fy fz _ <<<"$first"
pat "$(awk -v x="$fx" 'BEGIN { print x + 1.0 }') $fy $fz"
pnear vending "$device"
# Only the crowds' NPCs are measured (the street's own stand still).
crowd=Character.kab_tyger_claws_biker1_ranged1_saratoga_ma
# A crowd of each game's own, 8 m out on each V's side, or the nearest side
# from which it can walk to the machine (the partner's side of DEVICES_AT's
# is V's apartment in H10, behind its wall: research §13.205): ours and the
# partner's NPCs (each run by the game that spawned it, a proxy on the other).
# Within the machine's stimulus (12 m): only an NPC its area effect reaches
# is listed and comes (research §13.205; at 12 m they stood at 12.04 m, none
# listed, 2026-12-05).
# The partner's first, our V away: a guest's new NPC within 100 m of the
# host's V is held back (regions.md, the overlap; regions::kShare), what it
# ran before our V came stays its own (b30: its two never shared).
query here position
read -r hx hy hz _ <<<"$here"
at test-field
# The partner's crowd 90° round from ours (or the next side it can walk
# from): one of each within 2.5 m (tandem/twins.hpp kReach), the same
# record, is taken for one NPC run on both games and the partner's gives
# way; 3 m behind ours (11 m out) it never walked, ours standing in its lane
# as proxies there (5 runs of 5, 2026-12-21; research §13.205).
pcmd device crowd 2 "$device" 8 "$crowd" 90
partner_crowd "$place" "$crowd"
at "$hx $hy $hz"
# Powered and on: an unpowered machine glitches for nobody (52 NPCs within
# 30 m never moved, 2026-12-01); `device on` powers it (ForcePower, then
# ForceON), told to the partner.
# Back from the field (a loading screen): the machine streamed in first, or
# `device on` finds none and it stays unpowered (state none for 3 s after
# the command, then "unpowered": 2026-12-22).
await_value known != none 30 device "$device" state
cmd device on vending
await_value ours '~' '^on, ' 10 device "$device" state
# Ours 90° the other way round (or the next side it can walk from): from
# our V's side its lane to the stim source passed 1.5 m from our V and the
# partner's puppet, and both its walks read pathfinding failed true and
# false in turn and never set off (guest-133643, 2026-12-21; research
# §13.205), as the partner's crowd behind ours did.
cmd device crowd 2 "$device" 8 "$crowd" -90
# Both crowds there on both games (each game's two and the other's two
# proxies): asked again until they are, 10 s at most.
crowd_from=$SECONDS
while :; do
  npcs_near before ours "$place" 30 "$crowd"
  npcs_near pbefore partner "$place" 30 "$crowd"
  read -r count _ <<<"$before"
  read -r pcount _ <<<"$pbefore"
  if [ "$count" -ge 4 ] && [ "$pcount" -ge 4 ]; then break; fi
  ((SECONDS - crowd_from < 10)) || break
  sleep 0.5
done
expect_value "$count" '>=' 4
expect_value "$pcount" '>=' 4
# Where each NPC stands before the lure (by its session id, on both games).
npc_spots was ours "$place" 30 "$crowd"
npc_spots pwas partner "$place" 30 "$crowd"
mark
pmark
# Our V's distraction: told, played on the partner's copy from our puppet.
cmd device hack distract "$device"
expect "devices: hack distract $device [A-Za-z]+ at [0-9.]+ m: [0-9.]+ s, by our V" 10
expect "devices: $device [A-Za-z]+ hacked by our V \\(distraction, [0-9.]+ s\\): told" 10
expect_partner "devices: $device [A-Za-z]+ plays player [0-9]+'s distraction \\([0-9.]+ s of [0-9.]+\\), from its puppet" 10
# Who comes to look: the NPCs each game lists for it (the wheel's hover,
# played by our command and by the partner's copy), its own among them.
expect "devices: $device [A-Za-z]+ lists [0-9]+ willing investigator\\(s\\), [1-9][0-9]* of our game's" 10
expect_partner "devices: $device [A-Za-z]+ lists [0-9]+ willing investigator\\(s\\), [1-9][0-9]* of our game's" 10
await_value ours '~' 'glitching' 12 device "$device" state
pquery theirs device "$device" state
expect_value "$theirs" '~' 'glitching'
pquery phack device "$device" hack
expect_value "$phack" '~' '^player [0-9]+, '
expect_partner "devices: $device [A-Za-z]+ marked: hacked by player [0-9]+" 10
pquery pmarked device "$device" mark
expect_value "$pmarked" != 0
shotpair pair-device-distract
# Each game's investigator walks over, seen on both games: vanilla sends
# one NPC per investigation spot of the device, the rest turn and look
# (research §13.205: one of 4 walking moved their mean 1.3 m).
lure_investigators "$place" "$crowd" "$was" "$pwas"
shotpair pair-device-distract-looked
# Its end: on both at once (each copy's own timer), unmarked there.
expect_partner "devices: $device [A-Za-z]+ unmarked \\(player [0-9]+'s hack\\)" 45
pquery pend device "$device" state
expect_value "$pend" '~' '^[a-z]+, '
if grep -q glitching <<<"$pend"; then fail "the partner's copy still glitches: $pend"; fi
# Ours too (later only while our NPCs still look at it: vanilla's hold).
for _ in $(seq 1 20); do
  query end device "$device" state
  if ! grep -q glitching <<<"$end"; then break; fi
  sleep 2 # settle: asked every 2 s while it still glitches (no "not" in await_value)
done
if grep -q glitching <<<"$end"; then fail "ours still glitches 40 s after the partner's ended: $end"; fi
compare devices "$device"
reject_partner "devices: $device [A-Za-z]+ changed here \\(.*\\): asked of the host"
reject_partner "devices: $device [A-Za-z]+ will not become"
reject 'watchdog: game thread silent'
