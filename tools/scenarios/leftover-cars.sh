# The session ends with a partner at the wheel of its car copy here: the copy someone sat in goes once settled and out of our sight, through the plugin's gated removal, and the game goes on (a car copy deleted 0.3 s after an unmount froze the game: research vehicles.md §13.6, §13.416)
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instance a)
# docs/architecture/traffic.md, "Left over". The mock player drives round
# our V and is still at the wheel when we leave: its puppet is unseated and
# deleted, its copy parked, then ours to remove. Our V goes 300 m off
# (beyond 120 m the view does not matter; 150 m off, -765 on the test
# field's street, the game put V back where it stood within 6 s, 2026-12-20:
# 300 m, as glass-latecomer, stands): the copy is deleted on the game
# thread's frame once nobody has been in it for 5 s and the dispose gate
# finds its scene quiet. Unattended: every check is read from the log.
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --body female --drive-seconds 600
expect 'copy spawning' 30
expect 'seated in seat_front_left' 30
# (Re-seated once on the way as its car's copy spawns: read until it holds.)
await_value seat '~' "^$VEHICLE seat_front_left [0-9]+\$" 5 mounted puppet
# The session ends with the puppet at the wheel.
mark
cmd coop leave
expect 'coop: left the session' 10
expect 'player [0-9]+: deleting the body' 10
expect 'car left parked' 10
expect "leftovers: $VEHICLE someone sat in goes once settled and out of sight" 10
cmd leftovers
expect 'leftovers: [1-9][0-9]* waiting' 5
# (Its own copy, and any car with a rider the session had here besides: one
# taken over from a partner that had left, 2026-12-23. Every one goes.)
# Those gone before we left are not counted: they go in a session too, as
# two cars inherited in the scenario before did (6 for 4, 2026-12-24).
read -r waiting before < <(since | sed -nE 's/.*leftovers: ([0-9]+) waiting, ([0-9]+) removed.*/\1 \2/p' | tail -1)
query why leftovers why
note "before our V goes: the copy stays for: $why"
# Our V goes 300 m off.
cmd where
expect 'where: [-0-9.]+ ' 5
read -r x y z < <(since | grep -oE 'where: [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $2, $3, $4 }')
far=$(awk -v x="$x" 'BEGIN { print x + 300 }')
cmd teleport "$far $y $z"
expect "leftovers: $VEHICLE removed out of sight, [0-9.]+ m from our V" 30
await_value left = 0 20 leftovers
query removed leftovers removed
expect_value "$removed" = "$((before + waiting))"
# No freeze: the game thread ticks on after the deletion.
pause 8
reject 'watchdog: game thread silent'
# Back as the harness had it.
cmd teleport "$x $y $z"
cmd coop host
expect 'session: starting as host on UDP 27450' 10
