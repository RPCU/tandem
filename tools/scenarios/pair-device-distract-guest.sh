# Two games: the partner (a guest) distracts a vending machine with NPCs of both games near it; our copy (the host's) plays its hack from its puppet, marked "Hacked by" on ours, each game's own investigator (one per investigation spot, as vanilla) walks over, seen on both screens, and it ends on both at once
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# devices.md, "A device's quickhack, on every copy": a guest's hack, the
# host's copy playing it (its stimulus for the host's NPCs, its state said
# in the guest's name); the other side is pair-device-distract.
# Where: DEVICES_AT (a fixture or "X Y Z" by a vending machine with an
# investigation point), else h10, by its landing's machine (-1394.38
# 1278.22 123.06), where each game's investigators came (research §13.205).
# Not find_spot: the street machine it took (2d1bae5c116cdae7 at -1362.33
# 1273.51 35.70, no investigation point) gave no NPC of either game a
# reaction at all (no stim target, 2026-12-21).
# To look at: the machine glitching on both screens; the gangers of both
# crowds turning to it, one of each walking to it, on both; our minimap's
# mark in the partner's colour.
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
# The partner's crowd first, our V away (as pair-device-distract: a guest's
# new NPC within 100 m of the host's V is held back), 8 m out: within the
# machine's 12 m stimulus. Each crowd stands where it can walk to the
# machine past no lift door (`device crowd`: its V's side, else turned;
# H10's lift passengers took the host's lane, §13.205): the partner's side of
# the DEVICES_AT machine is V's apartment in H10, behind its wall, whence
# the crowd only turned (research §13.205).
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
# ForceON), told to the partner. The machine streamed in first (as
# pair-device-distract: back from the field, none for 3 s, 2026-12-22).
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
# The partner's distraction: its own copy at once, told; ours plays it from
# its puppet, and our word on the machine is in its name.
pcmd device hack distract "$device"
expect_partner "devices: $device [A-Za-z]+ hacked by our V \\(distraction, [0-9.]+ s\\): told" 10
expect "devices: $device [A-Za-z]+ plays player [0-9]+'s distraction \\([0-9.]+ s of [0-9.]+\\), from its puppet" 10
# Who comes to look: the NPCs each game lists for it (the wheel's hover,
# ours played by the partner's command and the copy here).
expect "devices: $device [A-Za-z]+ lists [0-9]+ willing investigator\\(s\\), [1-9][0-9]* of our game's" 10
expect_partner "devices: $device [A-Za-z]+ lists [0-9]+ willing investigator\\(s\\), [1-9][0-9]* of our game's" 10
expect "devices: $device [A-Za-z]+ after player [0-9]+'s request: [a-z]+, [a-z+]*glitching" 10
pause 2 # settle: the partner's own lines of its hack (its copy's settle) before its mark; no line says it settled
# From here the partner asks nothing of the machine: its glitch's end is
# its hack's, which ours ends too.
pmark
query ours device "$device" state
expect_value "$ours" '~' 'glitching'
pquery theirs device "$device" state
expect_value "$theirs" '~' 'glitching'
expect "devices: $device [A-Za-z]+ marked: hacked by player [0-9]+" 10
query marked device "$device" mark
expect_value "$marked" != 0
pquery pmarked device "$device" mark
expect_value "$pmarked" = 0
shotpair pair-device-distract-guest
# Each game's investigator walks over, seen on both games: vanilla sends
# one NPC per investigation spot of the device, the rest turn and look
# (research §13.205: one of 4 walking moved their mean 1.3 m).
lure_investigators "$place" "$crowd" "$was" "$pwas"
shotpair pair-device-distract-guest-looked
# Its end: ours unmarked; the partner never asks us to end it.
expect "devices: $device [A-Za-z]+ unmarked \\(player [0-9]+'s hack\\)" 45
for _ in $(seq 1 20); do
  pquery pend device "$device" state
  if ! grep -q glitching <<<"$pend"; then break; fi
  sleep 2 # settle: asked every 2 s while it still glitches (no "not" in await_value)
done
if grep -q glitching <<<"$pend"; then fail "the partner's copy still glitches: $pend"; fi
reject_partner "devices: $device [A-Za-z]+ changed here \\(.*\\): asked of the host"
reject_partner "devices: $device [A-Za-z]+ will not become"
reject "devices: $device [A-Za-z]+ plays player [0-9]+'s hack still"
reject 'watchdog: game thread silent'
