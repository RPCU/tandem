# As a guest on the back of the host's bike: the host's game is gone without a word, the session ends, our V is on its feet and no bike keeps our seat
# shellcheck shell=bash disable=SC2317
# vehicles.md, "On the back of a bike": our V let out as its rider leaves
# (TandemSystem.Leave), then TandemPillion.TakeBack, after a session that
# ended by its connection. `--vanish-at`: the mock host stops
# without saying goodbye.
ensure join
peer host --mode drive --drive-radius 4 --drive-speed 0 --body male --vehicle Vehicle.v_sportbike2_arch_player --vanish-at 45
expect 'in the session as player' 30
expect 'player 1: seated in seat_front_left' 30
cmd god on
cmd vehicle ride
expect "vehicle ride: in player 1's car, seat seat_back_left" 10
await_value seat '~' ' seat_back_left ' 15 mounted
expect 'pillion: our V holds the rider' 15
expect_peer 'vanishing \(--vanish-at\)' 60
expect 'session ended: the host is gone' 15
expect 'player 1: gone at the wheel, our V let out of their car' 5
expect 'pillion: our V lets go' 5
await_value afoot = none 15 mounted
pause 5 # the seat taken back within 2 s, or the bike gone with the host's copies
reject "bike seat kept"
shot pillion-host-lost
cmd god off
reject 'watchdog: game thread silent'
