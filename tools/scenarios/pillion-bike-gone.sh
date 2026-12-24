# As a guest who rode on the back of the host's bike: the bike, our seat on it, is removed under its rider, and the bike's next copy has the seat again and takes our V
# shellcheck shell=bash disable=SC2317
# vehicles.md, "On the back of a bike": the engine's teardown of a bike with
# the seat a session gave it. Our V is off it: removed under our V, any
# vehicle leaves it at the world's origin, and nothing of ours does that
# (SeatedInBy; pillion-host-lost has the way out when the copy must go).
ensure join
peer host --mode drive --drive-radius 4 --drive-speed 0 --drive-seconds 240 --body male --vehicle Vehicle.v_sportbike2_arch_player
expect 'in the session as player' 30
expect 'player 1: seated in seat_front_left' 30
expect 'pillion: Vehicle.v_sportbike2_arch_player has a seat behind its rider' 5
cmd god on
cmd vehicle ride
expect "vehicle ride: in player 1's car, seat seat_back_left" 10
await_value seat '~' ' seat_back_left ' 15 mounted
expect 'pillion: our V holds the rider' 15
cmd vehicle unride
expect 'pillion: our V lets go' 10
await_value afoot = none 15 mounted
pause 2 # settle: our V on its feet beside the bike
mark
cmd vehicle pillion gone
expect "vehicle pillion gone: player 1's bike, with our seat true, our V behind it false" 5
expect 'player 1: seated in seat_front_left' 30
expect 'pillion: Vehicle.v_sportbike2_arch_player has a seat behind its rider' 10
cmd vehicle ride
await_value seat '~' ' seat_back_left ' 15 mounted
expect 'pillion: our V holds the rider' 15
shot pillion-bike-gone-again
cmd vehicle unride
expect 'pillion: our V lets go' 10
cmd god off
reject 'watchdog: game thread silent'
