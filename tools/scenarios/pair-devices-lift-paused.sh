# Two games: a lift a quest pauses on its way (as q001's megabuilding lift) is still on its ride for the session; the partner's cabin arrives and stays there
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# Where: DEVICES_AT (a fixture or "X Y Z": a lift within 200 m; default
# h11-basement, its lift 64 m off, testing.md "Fixtures").
# To look at: our cabin stops between floors; the partner's cabin goes on,
# arrives and stays (it is not put back to the floor it left, the partner's
# V does not fall); once resumed, ours arrives where the partner's is.
ensure host
at "${DEVICES_AT:-h11-basement}"
partner_join
cmd device goto lift
expect 'devices: at lift [0-9a-f]+ LiftControllerPS: ' 10
read -r lift x y z < <(since | sed -nE 's/.*devices: at lift ([0-9a-f]+) LiftControllerPS: \(([-0-9.]+), ([-0-9.]+), ([-0-9.]+)\).*/\1 \2 \3 \4/p' | tail -1)
note "the lift: $lift"
pat "$(awk -v x="$x" 'BEGIN { print x + 0.8 }') $y $z"
pnear lift "$lift"
cmd device floor 0
await_value ride '~' '^at floor 0$' 60 device "$lift" ride
await_pvalue pride '~' '^at floor 0$' 30 device "$lift" ride
mark
pmark
cmd device floor 1
await_value ride '~' '^moving to 1$' 15 device "$lift" ride
# A quest holds ours on its way.
cmd device pause
expect "devices: lift $lift LiftControllerPS paused as a quest does \\(true\\)" 5
await_value ride '~' '^paused on its way to 1$' 10 device "$lift" ride
# The partner's, which no quest pauses, arrives and stays there.
await_pvalue pride '~' '^at floor 1$' 60 device "$lift" ride
pquery arrived position
pause 8
await_pvalue pride '~' '^at floor 1$' 5 device "$lift" ride
pquery later position
fell=$(awk -v a="$arrived" -v b="$later" 'BEGIN { split(a, p, " "); split(b, q, " "); d = q[3] - p[3]; print (d < 0 ? -d : d) }')
expect_value "$fell" '<' 1
await_value ride '~' '^paused on its way to 1$' 5 device "$lift" ride
shot pair-lift-paused
cmd device resume
expect "devices: lift $lift LiftControllerPS resumed as a quest does \\(true\\)" 5
await_value ride '~' '^at floor 1$' 60 device "$lift" ride
compare devices "$lift"
# Ours never said the floor it left while it was held, and no copy was
# sent back there.
reject "devices: $lift LiftControllerPS is now on, [a-z+]+, value 0"
reject "devices: $lift LiftControllerPS will not become"
reject_partner "devices: $lift LiftControllerPS will not become"
reject 'watchdog: game thread silent'
