# As the host, the nearest billboard near V switched off, broken, mended and on again: the guest hears each change, and the game's own state of the device is what was said
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-29 (sweep)
# devices.md ("Vending machines, ATMs, billboards: on, off, broken": the host's word, like any
# device); the guest's copy is pair-devices-billboard's.
# Where: a billboard 2 to 30 m from V (find_spot billboard).
# To look at: the screen dark when off, its broken look, its ads back at the end.
ensure host
find_spot billboard 2 30
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
cmd device near billboard
expect 'devices: nearest billboard [0-9a-f]+ [A-Za-z]+ at ' 10
device=$(since | grep -oE 'nearest billboard [0-9a-f]+' | tail -1 | cut -d' ' -f3)
note "the billboard: $device"
# A known start, whole and on (one the world left broken or off is
# mended and switched on first).
cmd device mend billboard
cmd device on billboard
await_value state '~' '^on, ' 12 device "$device" state
query before device "$device" state
note "its state before: $before"
# Off: the game's own state, then the guest told.
mark
cmd device off billboard
expect "devices: off $device [A-Za-z]+ at " 5
expect "devices: $device [A-Za-z]+ is now off, " 10
expect_peer "device $device \\(0x[0-9a-f]+\\): off, [a-z+]+, value -?[0-9]+ by player 1, played" 10
query off device "$device" state
expect_value "$off" '~' '^off, '
shot devices-billboard-off
# Broken.
mark
cmd device break billboard
expect "devices: $device [A-Za-z]+ is now off, [a-z+]*broken" 10
expect_peer "device $device \\(0x[0-9a-f]+\\): off, [a-z+]*broken[a-z+]*, value -?[0-9]+ by player 1, played" 10
query broken device "$device" state
expect_value "$broken" '~' 'broken'
shot devices-billboard-broken
# Back as it was: mended, on.
mark
cmd device mend billboard
expect "devices: $device [A-Za-z]+ is now off, " 10
cmd device on billboard
expect "devices: $device [A-Za-z]+ is now on, " 10
expect_peer "device $device \\(0x[0-9a-f]+\\): on, [a-z+]+, value -?[0-9]+ by player 1, played" 10
query after device "$device" state
expect_value "$after" = "$before"
reject "devices: $device [A-Za-z]+ will not become"
reject 'watchdog: game thread silent'
