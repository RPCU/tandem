# Two games: a lift a quest pauses on its way (as q001's megabuilding lift) is held on every game (kDevicePaused); once let go, both cabins arrive together
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# needs two games
# Where: DEVICES_AT (a fixture or "X Y Z": a lift within 200 m; default
# h11-basement, its lift 64 m off, testing.md "Fixtures").
# To look at: our cabin stops between floors, and so does the partner's
# (a ping later, protocol 55); once resumed, both arrive at the floor, the
# partner's V standing in its cabin (it does not fall).
ensure host
at "${DEVICES_AT:-h11-basement}"
partner_join
moved device goto lift
expect 'devices: at lift [0-9a-f]+ LiftControllerPS: ' 10
lift=$(since | sed -nE 's/.*devices: at lift ([0-9a-f]+) LiftControllerPS: .*/\1/p' | tail -1)
note "the lift: $lift"
# Our cabin to floor 0 first, our V on it; then the partner beside where
# our V came to rest: on the cabin, wherever it is (beside the controller
# at its height is the shaft while the cabin is at another floor: both Vs
# fell 44.7 m onto it, 2026-12-21). Put beside ours before floor 0, the
# partner stood where our cabin was, over its own at the other floor, and
# fell 44 m onto it ("did not hold", 2026-12-22).
cmd device floor 0
await_value ride '~' '^at floor 0$' 60 device "$lift" ride
query here position
read -r x y z _ <<<"$here"
pat "$(awk -v x="$x" 'BEGIN { print x + 0.8 }') $y $z"
pnear lift "$lift"
await_pvalue pride '~' '^at floor 0$' 30 device "$lift" ride
mark
pmark
cmd device floor 1
await_value ride '~' '^moving to 1$' 15 device "$lift" ride
# A quest holds ours on its way.
cmd device pause
expect "devices: lift $lift LiftControllerPS paused as a quest does \\(true\\)" 5
await_value ride '~' '^paused on its way to 1$' 10 device "$lift" ride
# The partner's is held too, where it is: the host's word says so.
await_pvalue pride '~' '^paused on its way to 1$' 10 device "$lift" ride
pause 8
await_value ride '~' '^paused on its way to 1$' 5 device "$lift" ride
await_pvalue pride '~' '^paused on its way to 1$' 5 device "$lift" ride
shot pair-lift-paused
cmd device resume
expect "devices: lift $lift LiftControllerPS resumed as a quest does \\(true\\)" 5
await_value ride '~' '^at floor 1$' 60 device "$lift" ride
await_pvalue pride '~' '^at floor 1$' 30 device "$lift" ride
pquery arrived position
pause 5
pquery later position
# The partner's V stands in its cabin at the floor (it does not fall).
fell=$(awk -v a="$arrived" -v b="$later" 'BEGIN { split(a, p, " "); split(b, q, " "); d = q[3] - p[3]; print (d < 0 ? -d : d) }')
expect_value "$fell" '<' 1
compare devices "$lift"
# Ours never said the floor it left while it was held, and no copy was
# sent back there.
reject "devices: $lift LiftControllerPS is now on, [a-z+]+, value 0"
reject "devices: $lift LiftControllerPS will not become"
reject_partner "devices: $lift LiftControllerPS will not become"
reject 'watchdog: game thread silent'
