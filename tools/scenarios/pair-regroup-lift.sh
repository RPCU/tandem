# Two games: the partner's regroup to our V standing in a lift's cabin at the top of its shaft lands it in the cabin beside our V (or at its own place there), with no hard landing and no landing lost
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-22 (instances a and c)
# Where: DEVICES_AT (a fixture or "X Y Z": a lift within 200 m; default
# h11-basement, its lift 64 m off, testing.md "Fixtures"). Its floor 1 is
# the top of its shaft, the controller's height (27.31; floor 0 is 9 s of
# ride below); the controller stays at the top, its position is not the
# cabin's (a probe, 2026-12-22).
# The real way (Travel.JoinPlayer, as the map's "Join"), not the test's
# teleport: 2 m behind our V is often outside a small cabin, over its shaft,
# and the partner's cabin may still be on its way (travel.md, "Landing": held
# at the spot, then the partner's feet; pair-devices-lift-paused 2026-12-22:
# the teleport beside our V fell 44 m down the shaft).
# To look at (the shots): both Vs in the cabin at the top.
# (The test roles name our host's V Victor, the partner's Alan.)
ensure host
at "${DEVICES_AT:-h11-basement}"
partner_join
# The partner stays at the bottom; our V to the lift, then its cabin to the top.
pquery low position
# Beside the lift on its top landing (4 m off its controller, our side),
# its cabin called up, then our V into it (goto's own 1.5 m): put
# there first with the cabin at the bottom (floor 0 called), our V stood
# over the shaft, its landing guard let go after 14 s and it fell 44 m
# (2026-12-22).
moved device goto lift 4
expect 'devices: at lift [0-9a-f]+ LiftControllerPS: ' 10
lift=$(since | sed -nE 's/.*devices: at lift ([0-9a-f]+) LiftControllerPS: .*/\1/p' | tail -1)
note "the lift: $lift"
cmd device floor 1
await_value ride '~' '^at floor 1$' 60 device "$lift" ride
await_pvalue pride '~' '^at floor 1$' 30 device "$lift" ride
moved device goto lift
query here position
# Our V stands in its cabin high over the partner: the shaft is under the
# spot behind it.
up=$(awk -v a="$low" -v b="$here" 'BEGIN { split(a, p, " "); split(b, q, " "); print q[3] - p[3] }')
expect_value "$up" '>' 20
mark
pmark
pcmd regroup Victor
expect_partner 'travel: regroup with Victor: on the way' 5
expect_partner 'travel: arrived next to Victor' 60
psince | grep -E 'landing: ' | cut -c1-200 || true
pause 5
pquery arrived position
pause 5
pquery later position
shot pair-regroup-lift
pshot pair-regroup-lift-partner
# It stands at our V's height (in the cabin, or on its floor's landing) and
# stays there.
level=$(awk -v a="$here" -v b="$later" 'BEGIN { split(a, p, " "); split(b, q, " "); d = q[3] - p[3]; print (d < 0 ? -d : d) }')
expect_value "$level" '<' 2
fell=$(awk -v a="$arrived" -v b="$later" 'BEGIN { split(a, p, " "); split(b, q, " "); d = q[3] - p[3]; print (d < 0 ? -d : d) }')
expect_value "$fell" '<' 1
# No fall heard on ours (its puppet's landing efforts), none left to the
# game's rescue.
reject 'audio: player [0-9]+ (very )?hard landing'
reject_partner 'degraded: fallback landing lost'
reject_partner 'landing: our V fell to'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
