# our V rides in a partner's car whose driver's game freezes 1.5 s every 8 s: the copy brakes and goes on with its car, never put
# shellcheck shell=bash disable=SC2317
# To look at, from the seat, once: the car brakes hard, waits, and sets off
# again with its driver's; it never jumps. The wait must read as a car that
# stands, not as a game that hangs: our camera turns and the street goes on
# (three pictures of one wait: ride-frozen-*). And what stands ahead of a car
# that waits beyond its driver's: a wall, a crossing car. (Not run in game: the bar on the car's
# change of speed is the replays' 0.6 m/s at 30 fps with room: a car put
# 0.13 m off in a frame passes it.) DRIVE_SPEED: the car's, in m/s
# (ride-frozen-slow: 2.5).
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --body male --drive-seconds 90 --drive-radius 60 --drive-speed "${DRIVE_SPEED:-8}" --latency 20 --jitter 10 --freeze 1.5
expect 'copy spawning' 40
expect 'seated in seat_front_left' 40
cmd vehicle ride
expect "vehicle ride: in player [0-9]+'s car, seat " 10
pause 6 # settle: our V's way into the seat, the first moves of the ride
mark
seats_watch
cmd vehicle camera watch on
expect "car of player [0-9]+: its driver's game is frozen" 20
shot ride-frozen-brakes
pause 0.6 # (the wait: 1.2 s of the 1.5 are left once it is said)
shot ride-frozen-waits
expect 'ride camera: [0-9]+ frames' 20
shot ride-frozen-after
pause 40 # the ride through five freezes: what is judged below
cmd vehicle camera watch off
seats_kept
synced
freezes=$(since | grep -cE "car of player [0-9]+: its driver's game is frozen" || true)
expect_value "$freezes" '>=' 3
worst=$(since | sed -n 's/.*ride camera: .*car speed change [0-9.]* m\/s rms, \([0-9.]*\) max.*/\1/p' | sort -n | tail -1)
note "the car's speed changed by $worst m/s in a frame at most"
awk -v worst="${worst:-99}" 'BEGIN { exit !(worst < 4) }' || fail "the car's speed changed by $worst m/s in one frame (4 at most)"
reject 'car of player [0-9]+: a new stream'
reject 'car of player [0-9]+: put on its states \((a jump|farther)'
reject 'watchdog: game thread silent'
