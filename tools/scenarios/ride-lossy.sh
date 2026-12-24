# our V rides in a partner's car over a link that loses 0.2 to 1 s of states at a time: the copy eases back each time, never put
# shellcheck shell=bash disable=SC2317
# To look at, from the seat: the car drifts back onto its way within 1 to 3 s
# of a loss, and never jumps. (Not run in game: the bar on the car's change of
# speed is the replays' 0.9 m/s with room for the engine's own.) DRIVE_SPEED:
# the car's, in m/s (ride-lossy-slow: 2.5).
ensure host
# Bursts of 25 datagrams on average, some 0.3 s of what a driving player sends.
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --body male --drive-seconds 90 --drive-speed "${DRIVE_SPEED:-8}" --latency 20 --jitter 10 --loss 10 --burst 25
expect 'copy spawning' 40
expect 'seated in seat_front_left' 40
cmd vehicle ride
expect "vehicle ride: in player [0-9]+'s car, seat " 10
pause 6 # settle: our V's way into the seat, the first moves of the ride
mark
seats_watch
cmd vehicle camera watch on
expect 'ride camera: [0-9]+ frames' 20
pause 40 # the ride under losses: what is judged below
cmd vehicle camera watch off
seats_kept
# (On a link that lost nothing, nothing is judged.)
expect_peer 'bad network: [0-9]+ datagrams through, [1-9][0-9]* lost' 10
synced
worst=$(since | sed -n 's/.*ride camera: .*car speed change [0-9.]* m\/s rms, \([0-9.]*\) max.*/\1/p' | sort -n | tail -1)
note "the car's speed changed by $worst m/s in a frame at most"
awk -v worst="${worst:-99}" 'BEGIN { exit !(worst < 4) }' || fail "the car's speed changed by $worst m/s in one frame (4 at most)"
reject 'car of player [0-9]+: a new stream'
reject 'car of player [0-9]+: put on its states \((a jump|farther)'
reject 'watchdog: game thread silent'
