# As a guest seated in the host's scene ride: the scene turns into a shooting section (the ride goes on as a plain ride); our V keeps its seat until the host gets out
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance a)
ensure join
# A four-seat car: the NPC drives, the host beside it; a scene for 15 s, a
# plain ride after it (a chase: V leans out, the state machine leaves Scene),
# out at 45 s.
peer host --mode drive --vehicle Vehicle.v_standard25_mahir_supron_player --seat seat_front_right --scene --scene-seconds 15 --driver-npc Character.Panam --body male --drive-seconds 45
expect 'in the session as player' 30
expect 'copy spawning' 30
expect "ride: seated in seat_[a-z_]+ of player 1's scene ride" 40
expect_peer 'the scene ride goes on as a plain ride' 30
expect 'player 1: ride 2' 10
# Still seated 10 s into the plain ride: not put out on the road.
pause 10 # settle: the plain ride goes on, our V must still be seated (the reject below)
reject "ride: player 1's scene ride is over, out of its seat"
expect_peer 'player [0-9]+ sits in .* \(seat .*car of player 1\)' 10
# The host gets out: the ride is over, out again.
expect_peer 'out of the car' 60
expect "ride: player 1's scene ride is over, out of its seat" 10
reject 'watchdog: game thread silent'
