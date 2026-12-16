# As the host, the nearest vending machine near V switched off, broken, mended and on again: the guest hears each change, and the game's own state of the device is what was said
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-29 (sweep)
# devices.md ("Vending machines, ATMs, billboards: on, off, broken": the host's word, like any
# device); the guest's copy is pair-devices-vending's.
# Where: a vending machine 2 to 30 m from V (find_spot vending).
# To look at: the machine's screen and lights dark when off, its broken look, lit again at the end.
# A broken piece of a physical destruction node near the spot (a bin, a
# barrel), held or put at its rest, keeps its collisions: its pieces
# take their level's filter and a body's level cannot be read (props.md,
# "Held"; the 2026-12-16 sweep failed on it). Not this test's subject.
allow_fallback "prop held colliding"
ensure host
find_spot vending 2 30
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
cmd device near vending
expect 'devices: nearest vending [0-9a-f]+ [A-Za-z]+ at ' 10
device=$(since | grep -oE 'nearest vending [0-9a-f]+' | tail -1 | cut -d' ' -f3)
note "the vending machine: $device"
# A known start, whole and on (one the world left broken or off is
# mended and switched on first).
cmd device mend vending
cmd device on vending
await_value state '~' '^on, ' 12 device "$device" state
query before device "$device" state
note "its state before: $before"
# Off: the game's own state, then the guest told.
mark
cmd device off vending
expect "devices: off $device [A-Za-z]+ at " 5
expect "devices: $device [A-Za-z]+ is now off, " 10
expect_peer "device $device \\(0x[0-9a-f]+\\): off, [a-z+]+, value -?[0-9]+ by player 1, played" 10
query off device "$device" state
expect_value "$off" '~' '^off, '
shot devices-vending-off
# Broken.
mark
cmd device break vending
expect "devices: $device [A-Za-z]+ is now off, [a-z+]*broken" 10
expect_peer "device $device \\(0x[0-9a-f]+\\): off, [a-z+]*broken[a-z+]*, value -?[0-9]+ by player 1, played" 10
query broken device "$device" state
expect_value "$broken" '~' 'broken'
shot devices-vending-broken
# Back as it was: mended, on.
mark
cmd device mend vending
expect "devices: $device [A-Za-z]+ is now off, " 10
cmd device on vending
expect "devices: $device [A-Za-z]+ is now on, " 10
expect_peer "device $device \\(0x[0-9a-f]+\\): on, [a-z+]+, value -?[0-9]+ by player 1, played" 10
query after device "$device" state
expect_value "$after" = "$before"
reject "devices: $device [A-Za-z]+ will not become"
reject 'watchdog: game thread silent'
