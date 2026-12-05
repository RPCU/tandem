# Two games: the partner (a guest) distracts a vending machine with NPCs of both games near it; our copy (the host's) plays its hack from its puppet, marked "Hacked by" on ours, both games' NPCs walk over on both screens, and it ends on both at once
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# devices.md, "A device's quickhack, on every copy": a guest's hack, the
# host's copy playing it (its stimulus for the host's NPCs, its state said
# in the guest's name); the other side is pair-device-distract.
# Where: DEVICES_AT, else a vending machine 2 to 30 m from V (find_spot).
# To look at: the machine glitching on both screens; the gangers of both
# crowds walking to it on both; our minimap's mark in the partner's colour.
ensure host
at_device DEVICES_AT vending 2 30
partner_join
cmd device near vending
expect 'devices: nearest vending [0-9a-f]+ [A-Za-z]+ at ' 10
device=$(since | grep -oE 'nearest vending [0-9a-f]+' | tail -1 | cut -d' ' -f3)
note "the machine: $device"
query place device "$device" where
expect_value "$place" '~' '^-?[0-9.]+ -?[0-9.]+ -?[0-9.]+$'
read -r x y z <<<"$place"
pat "$(awk -v x="$x" 'BEGIN { print x + 4.0 }') $y $z"
pnear vending "$device"
# Only the crowds' NPCs are measured (the street's own stand still).
crowd=Character.kab_tyger_claws_biker1_ranged1_saratoga_ma
# The partner's crowd first, our V away (as pair-device-distract: a guest's
# new NPC within 100 m of the host's V is held back), 8 m out: within the
# machine's 12 m stimulus.
query here position
read -r hx hy hz _ <<<"$here"
at test-field
pcmd device crowd 2 "$device" 8
partner_crowd "$place" "$crowd"
at "$hx $hy $hz"
# Powered and on: an unpowered machine glitches for nobody (52 NPCs within
# 30 m never moved, 2026-12-01); `device on` powers it (ForcePower, then
# ForceON), told to the partner.
cmd device on vending
await_value ours '~' '^on, ' 10 device "$device" state
cmd device crowd 2 "$device" 8
# Both crowds there on both games (each game's two and the other's two
# proxies): asked again until they are, 10 s at most.
crowd_from=$SECONDS
while :; do
  npcs_near before ours "$place" 30 "$crowd"
  npcs_near pbefore partner "$place" 30 "$crowd"
  read -r count mean <<<"$before"
  read -r pcount pmean <<<"$pbefore"
  if [ "$count" -ge 4 ] && [ "$pcount" -ge 4 ]; then break; fi
  ((SECONDS - crowd_from < 10)) || break
  sleep 0.5
done
expect_value "$count" '>=' 4
expect_value "$pcount" '>=' 4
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
# (Asked again until both crowds are 1.5 m nearer, 20 s at most: they
# stroll, 1.2 m in the first 10 s at Arasaka plaza, 2026-12-05.)
walk_from=$SECONDS
while :; do
  npcs_near after ours "$place" 30 "$crowd"
  npcs_near pafter partner "$place" 30 "$crowd"
  read -r _ mean2 <<<"$after"
  read -r _ pmean2 <<<"$pafter"
  if awk -v a="$mean2" -v b="$pmean2" -v m="$mean" -v p="$pmean" 'BEGIN { exit !(a < m - 1.5 && b < p - 1.5) }'; then break; fi
  ((SECONDS - walk_from < 20)) || break
  sleep 0.5
done
expect_value "$mean2" '<' "$(awk -v m="$mean" 'BEGIN { print m - 1.5 }')"
expect_value "$pmean2" '<' "$(awk -v m="$pmean" 'BEGIN { print m - 1.5 }')"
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
