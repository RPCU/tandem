# A partner rides in a car an AI drives (a cab, a quest car): its game runs it, the copy follows, the puppet in its seat
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-27 (#135)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --vehicle Vehicle.v_standard25_mahir_supron_player --seat seat_front_right --body female --drive-seconds 20
expect 'copy spawning' 30
expect 'seated in seat_front_right' 30
expect 'player [0-9]+: ride 2 ' 10
# Mounted in the copy, in that seat, as the game holds it.
# (Re-seated once on the way as its car's copy spawns: read until it holds.)
await_value theirs '~' '^Vehicle\.v_standard25_mahir_supron_player seat_front_right [0-9]+$' 5 mounted puppet
seats_watch
shot ride
# Our V gets in too: a free seat of the copy, never the puppet's.
cmd vehicle ride
expect "vehicle ride: in player [0-9]+'s car, seat seat_back_(left|right)" 10
# Our V too, in a back seat of the same car (its entity).
query ours mounted
expect_value "$ours" '~' '^Vehicle\.v_standard25_mahir_supron_player seat_back_(left|right) [0-9]+$'
expect_value "${ours##* }" = "${theirs##* }"
cmd ride
expect 'ride: its seats:.*seat_front_right\(taken\)' 5
pause 3 # settle: our V's way into the seat over before it gets out (the mount is said at once; no line says the entering ended)
seats_kept
cmd vehicle unride
expect 'player [0-9]+: on foot' 30
expect 'player [0-9]+: ride 0 ' 10
expect 'player [0-9]+: stands on foot, our controller on its body' 15
# Both out of the car, as the game holds it.
query afoot mounted
expect_value "$afoot" = none
query gone mounted puppet
expect_value "$gone" = none
reject 'watchdog: game thread silent'
