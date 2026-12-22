# Two games: our V (the host) overloads a generator (a short circuit: its EMP, its smoke, the generator gone); the partner's copy plays the same overload from our puppet, marked there while it lasts, and ends disabled as ours
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# needs two games
# devices.md, "A device's quickhack, on every copy" (OverloadDevice on a
# FuseBoxControllerPS that is a generator).
# Where: DEVICES_AT, else a generator 2 to 30 m from V (find_spot).
# To look at: the generator's sparks and smoke, then its wreck, on both
# screens; the partner's minimap mark while it overloads.
ensure host
at_device DEVICES_AT generator 2 30
partner_join
cmd device near generator
expect 'devices: nearest generator [0-9a-f]+ [A-Za-z]+ at ' 10
device=$(since | grep -oE 'nearest generator [0-9a-f]+' | tail -1 | cut -d' ' -f3)
note "the generator: $device"
query place device "$device" where
expect_value "$place" '~' '^-?[0-9.]+ -?[0-9.]+ -?[0-9.]+$'
read -r x y z <<<"$place"
pat "$(awk -v x="$x" 'BEGIN { print x + 4.0 }') $y $z"
pnear generator "$device"
mark
pmark
cmd device hack overload "$device"
expect "devices: hack overload $device [A-Za-z]+ at [0-9.]+ m: [0-9.]+ s, by our V" 10
expect "devices: $device [A-Za-z]+ hacked by our V \\(overload, [0-9.]+ s\\): told" 10
expect_partner "devices: $device [A-Za-z]+ plays player [0-9]+'s overload \\([0-9.]+ s of [0-9.]+\\), from its puppet" 10
expect_partner "devices: $device [A-Za-z]+ marked: hacked by player [0-9]+" 10
shotpair pair-device-shortcircuit
# Its end: the generator disabled on both, the partner's mark gone.
expect_partner "devices: $device [A-Za-z]+ unmarked \\(player [0-9]+'s hack\\)" 45
await_value ours '~' '^disabled, ' 13 device "$device" state
await_pvalue theirs '~' '^disabled, ' 10 device "$device" state
shotpair pair-device-shortcircuit-after
compare devices "$device"
reject_partner "devices: $device [A-Za-z]+ changed here \\(.*\\): asked of the host"
reject_partner "devices: $device [A-Za-z]+ will not become"
reject 'watchdog: game thread silent'
