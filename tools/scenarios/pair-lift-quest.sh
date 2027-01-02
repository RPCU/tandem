# Two games: a lift as a quest drives it: its speed set, the partner's cabin arrives with ours; put at a floor and back within 2 s with the partner aboard, the partner's goes there with its V
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# Where: DEVICES_AT (a fixture or "X Y Z": a lift within 200 m; default
# h11-basement, its lift 64 m off, testing.md "Fixtures").
# A session of 2027-01-01 (Konpeki): the host's quest put its lift at floor 1
# and back at 0 two seconds later; the guest's rode up, and stayed at 1 for 14
# minutes ("will not become what the host has").
# To look at: the partner's V stands in its cabin after each jump.
ensure host
at "${DEVICES_AT:-h11-basement}"
partner_join
moved device goto lift
expect 'devices: at lift [0-9a-f]+ LiftControllerPS: ' 10
lift=$(since | sed -nE 's/.*devices: at lift ([0-9a-f]+) LiftControllerPS: .*/\1/p' | tail -1)
note "the lift: $lift"
cmd device floor 0
await_value ride '~' '^at floor 0$' 60 device "$lift" ride
query here position
read -r x y z _ <<<"$here"
pat "$(awk -v x="$x" 'BEGIN { print x + 0.8 }') $y $z"
pnear lift "$lift"
await_pvalue pride '~' '^at floor 0$' 30 device "$lift" ride
# A quest's speed, ours alone: the partner's goes as fast.
pmark
cmd device lift pace 6000
expect_partner "lifts: $lift goes as the host's: 6000 mm/s" 10
mark
pmark
cmd device floor 1
await_value ride '~' '^at floor 1$' 60 device "$lift" ride
await_pvalue pride '~' '^at floor 1$' 2 device "$lift" ride
# Put at floor 0, then back, as the quest did.
pquery top position
mark
pmark
cmd device lift put 0
expect "lifts: $lift was put at floor 0, from 1: told" 5
expect_partner "lifts: $lift put at floor 0, as the host's, our V with it" 5
await_pvalue pride '~' '^at floor 0$' 3 device "$lift" ride
pause 1
pquery bottom position
went=$(awk -v a="$top" -v b="$bottom" 'BEGIN { split(a, p, " "); split(b, q, " "); d = q[3] - p[3]; print (d < 0 ? -d : d) }')
expect_value "$went" '>' 2
mark
pmark
cmd device lift put 1
cmd device lift put 0
pause 4 # settle: both jumps heard and done
await_value ride '~' '^at floor 0$' 5 device "$lift" ride
await_pvalue pride '~' '^at floor 0$' 5 device "$lift" ride
happened 1 'lift put at a floor and back'
compare devices "$lift"
reject_partner "devices: $lift LiftControllerPS will not become"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
