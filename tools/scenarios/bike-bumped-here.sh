# As the host, a guest's bike rides round and runs into a bike that stands on our game only: its rider stays in its seat here, as on its own game
# shellcheck shell=bash disable=SC2317,SC2154
# vehicle-combat.md, "What a vehicle runs into is its driver's game's";
# research vehicles.md §13.515. Until 2026-12-24 the game threw the rider's
# puppet off 0.4 s after the touch, and it was back a second later. The mock
# player circles where our V first stood (12 m, 10 m/s); a parked bike is put
# on that circle by our V, which then goes back to its middle.
ensure host
cmd god on
query here position
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --vehicle Vehicle.v_sportbike2_arch_player --body male --drive-seconds 90 --drive-radius 12 --drive-speed 10
expect 'copy spawning' 30
expect 'seated in seat_front_left' 30
seats_watch
# (Facing +Y: it comes 2.5 m ahead of our V, on the circle's edge.)
at "$(awk '{ print $1 + 12, $2 - 2.5, $3, 0 }' <<<"$here")"
cmd vehicle pillion solo Vehicle.v_sportbike1_yaiba_kusanagi_player
expect 'vehicle pillion solo: Vehicle.v_sportbike1_yaiba_kusanagi_player spawning \(true\)' 5
at "$here"
expect "wheels: a partner's bike .* hit something here at [0-9.]+ m/s: its rider is its own game's to throw off" 40
shot bike-bumped-here
pause 12 # settle: another round and a half, into it again if it still stands there
happened 1 "a partner's bike ran into a bike of our game alone"
seats_kept
await_value rider '~' ' seat_front_left ' 5 mounted puppet
reject 'player [0-9]+: not in its seat seat_front_left by the engine'
cmd vehicle pillion solo gone
cmd god off
reject 'watchdog: game thread silent'
