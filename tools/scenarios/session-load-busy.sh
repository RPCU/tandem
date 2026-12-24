# The host loads a save while its V is busy, in a slow motion and in a gunfight from its car: on the partner's game none of it is on after the load
# shellcheck shell=bash disable=SC2317
# session.md, "A save loaded inside the session": the loaded world's scripts
# start from nothing on and say only a change; before, the partner kept the
# puppet held at the old seat and its NPCs slowed round it.
ensure host
cmd god on
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
expect 'joined \(player [0-9]+' 20
cmd test give Items.Preset_Lexington_Default
expect 'test give: Items.Preset_Lexington_Default given \(.*\), drawn' 10
take_car
await_value world = running 15 world
cmd wheels draw
expect_peer 'player 1 in vehicle 0x[0-9a-f]+: driver combat' 10
cmd busy workspot
expect 'activities: our V is busy [a-z ]*workspot' 10
expect_peer 'player 1 is busy: ' 10
cmd time test 0.25 600
expect_peer 'player 1: time abilities 0x1 \(world speed 0.25\)' 10
mark
cmd test reload
expect 'test reload: loading our last save' 10
expect 'session: a world loaded inside the session' 120
expect_peer 'player 1 is free again' 30
expect_peer 'player 1: time abilities 0x0' 30
expect_peer 'player 1 in vehicle 0x[0-9a-f]+: none' 30
reject 'session: starting as host'
reject 'watchdog: game thread silent'
