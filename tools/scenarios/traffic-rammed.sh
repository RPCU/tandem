# As host: a guest's car rams our driven street cars on its screen: each is pushed out of its lane here, and drives on again
# shellcheck shell=bash disable=SC2317,SC2154
# traffic.md, "A ram" (TandemTraffic.Shoves, ShovedAgain): before, only the
# driver honked. The mock guest rams one every 6 s (--ram-driven), its own car
# far from it, so our game feels nothing itself.
# To look at: traffic-rammed: a car knocked off its line, then on its way.
ensure host
at "${TRAFFIC_AT:-drake-ave}"
pause 5 # settle: the street's traffic comes round our V before the guest joins
mark
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --ram-traffic 6 --ram-driven
expect 'joined \(player [0-9]+' 20
expect_peer 'street: rammed vehicle' 40
expect "street: vehicle [0-9]+ of ours pushed by a partner's car" 10
shot traffic-rammed
expect "street: vehicle [0-9]+ of ours pushed by a partner's car, out of its lane" 40
expect 'street: vehicle [0-9]+ back into the traffic after the push' 30
car=$(since | grep -oE 'vehicle [0-9]+ back into the traffic' | head -1 | awk '{ print $2 }')
pause 6 # measure: it drives on
cmd street list
expect "street list: $car " 5
note "$(since | grep -oE "street list: $car .*" | tail -1 | cut -c1-220)"
happened "$(since | grep -c "of ours pushed by a partner's car")" 'street cars of ours pushed'
reject 'watchdog: game thread silent'
