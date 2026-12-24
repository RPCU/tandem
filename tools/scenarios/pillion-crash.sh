# As a guest on the back of the host's bike: the host is knocked off it at speed, our V comes off with it, knocked down, and stands up again
# shellcheck shell=bash disable=SC2317
# vehicles.md, "On the back of a bike": TandemPillion.RiderOff, core
# pillion::FallsWith.
ensure join
peer host --mode drive --body male --vehicle Vehicle.v_sportbike2_arch_player --exit-at 40 --exit-kind knocked
expect 'in the session as player' 30
expect 'player 1: seated in seat_front_left' 30
cmd god on
cmd vehicle ride
expect "vehicle ride: in player 1's car, seat seat_back_left" 10
await_value seat '~' ' seat_back_left ' 15 mounted
expect "pillion: our V's eyes settled: " 10
seats_watch
shot pillion-crash-riding
# (the mock sends no riding pose: its body sits as the game's own graph has it)
cmd vehicle camera close
pause 2 # settle: the camera behind the bike; no line says it
shot pillion-crash-riding-behind
seats_kept
cmd vehicle camera fpp
expect_peer 'out of the car the hard way \(kind 3\)' 60
expect 'wheels: our V left vehicle [0-9]+ the hard way \(kind 3' 10
expect 'pillion: player 1 came off its bike \(kind 3, [0-9.]+ m/s\): our V falls with it' 5
shot pillion-crash-falling
await_value afoot = none 10 mounted
pause 6 # settle: the knockdown over, our V on its feet
shot pillion-crash-after
cmd god off
reject 'watchdog: game thread silent'
