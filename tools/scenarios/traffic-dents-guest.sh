# As a guest: a host's parked car dented on its screen shows the same dents and the same bumper off on ours
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
ensure join
host_world - --mode idle --body female --traffic 2 --dent-traffic 20
expect 'in the session as player' 30
expect_peer 'street: 2 cars of .* round player' 30
await_report 15 'street count: [0-9]+ \(0 run by us, 3 shown as proxies; 1 parked' street count
expect_peer 'street: vehicle 0x[0-9a-f]+ dented, its front bumper off' 40
hex=$(grep -oE 'street: vehicle 0x[0-9a-f]+ dented' "$peer_log" | tail -1 | awk '{ print $3 }')
car=$((hex))
# Our proxy of it: the host's grid (its 16 cells add up to 3.3) and one part off.
await_report 13 "street list: $car proxy .* dents 3\.[0-9]+ parts 1" street list
# Set once: the body reports our own set as a dent (the engine queues its
# event), which is not one of ours to put back (it was, every second for
# good, until 2026-12-13). Read on that car alone (its vehicle ref, the
# street bit 0x80000000 on its id): the report's count is every copy's
# since the game started, and the host's two cars driving round are
# rightly put back when a contact here dents them (2026-12-21: 7, the
# parked car's none).
ref=$((car | 0x80000000))
pause 5
reject "wheels: vehicle $ref dented here"
await_report 10 "street list: $car proxy .* dents 3\.[0-9]+ parts 1" street list
shot traffic-dents-guest
reject 'watchdog: game thread silent'
