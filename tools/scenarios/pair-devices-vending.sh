# Two games: the host switches the vending machine beside both Vs off and breaks it; the partner's game shows it off and broken too, then on and whole again
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-11-29 (sweep)
# parity.md row 25 (Vending machines, ATMs: on, off, broken: the host's word); the
# mock guest's side is devices-vending.
# Where: a vending machine 2 to 30 m from V (find_spot vending).
# To look at: the machine dark and broken on both screens, then lit on both.
# A broken piece of a physical destruction node near the spot (a bin, a
# barrel), held or put at its rest, keeps its collisions: its pieces
# take their level's filter and a body's level cannot be read (props.md,
# "Held"; the 2026-12-16 sweep failed on it). Not this test's subject.
allow_fallback "prop held colliding"
ensure host
find_spot vending 2 30
partner_join
cmd device near vending
expect 'devices: nearest vending [0-9a-f]+ [A-Za-z]+ at ' 10
device=$(since | grep -oE 'nearest vending [0-9a-f]+' | tail -1 | cut -d' ' -f3)
note "the vending machine: $device"
cmd where
expect 'where: [-0-9.]+ ' 5
read -r x y z < <(since | grep -oE 'where: [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $2, $3, $4 }')
pat "$(awk -v x="$x" 'BEGIN { print x + 1.0 }') $y $z"
# A known start, whole and on, the same on both.
cmd device mend vending
cmd device on vending
await_value before '~' '^on, ' 16 device "$device" state
await_pvalue pbefore = "$before" 10 device "$device" state
compare devices "$device"
# Off and broken on ours: the partner's copy follows.
mark
pmark
cmd device off vending
expect "devices: $device [A-Za-z]+ is now off, " 10
cmd device break vending
expect "devices: $device [A-Za-z]+ is now off, [a-z+]*broken" 10
await_value ours '~' '^off, .*broken' 13 device "$device" state
await_pvalue theirs = "$ours" 10 device "$device" state
shotpair pair-devices-vending-broken
compare devices "$device"
# Whole and on again on both.
mark
pmark
cmd device mend vending
# Mended before it is switched on (each change its own word).
expect "devices: $device [A-Za-z]+ is now off, " 12
cmd device on vending
expect "devices: $device [A-Za-z]+ is now on, " 10
await_value after = "$before" 13 device "$device" state
await_pvalue pafter = "$before" 10 device "$device" state
compare devices "$device"
reject_partner "devices: $device [A-Za-z]+ will not become"
reject 'watchdog: game thread silent'
