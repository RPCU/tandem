# Two games: a car of ours blown up is a wreck on both games where it burned, and still one, in its place, for a partner that joins after
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# The host's cars round the test field are ours (the host's world). The only
# parked one within 40 m is Judy's van, a quest's: the command takes an
# ordinary car of ours within 100 m (inside the 120 m sharing range), one
# standing first.
ensure host
partner_join
pause 5 # settle: the test field's parked cars shared with the partner before one blows (no line says so)
mark
pmark
cmd street blow 100
expect 'street blow: car [0-9]+ ' 5
car=$(since | grep -oE 'street blow: car [0-9]+' | tail -1 | awk '{ print $4 }')
read -r x y z < <(since | grep -oE 'street blow: car [0-9]+ \S+ at \S+ \S+ \S+' | tail -1 | awk '{ print $7, $8, $9 }' | tr -d ,)
# It burns, then blows (the game's own: about 10 s).
pause 15 # settle: time-based: the blast is over before the lists (the car reads as destroyed from the burn on: no line says it blew)
row() { grep -oE "street list: $car (ours|proxy) .* wreck [01]" | tail -1; }
place() { sed -E 's/.* at (\S+) (\S+) (\S+) yaw.*/\1 \2 \3/'; }
await_report 13 "street list: $car (ours|proxy) .* wreck 1" street list
await_preport 13 "street list: $car (ours|proxy) .* wreck 1" street list
mine=$(since | row)
theirs=$(psince | row)
[[ $mine == *"wreck 1" ]] || fail "car $car is no wreck on our game: $mine"
[[ $theirs == *"wreck 1" ]] || fail "car $car is no wreck on the partner's: ${theirs:-not listed}"
gap=$(awk -v a="$(place <<<"$mine")" -v b="$(place <<<"$theirs")" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.2f", sqrt((p[1]-q[1])^2 + (p[2]-q[2])^2 + (p[3]-q[3])^2) }')
expect_value "$gap" '<' 1.0
shotpair proof-wreck
# A late joiner: the partner leaves and comes back.
pcmd coop leave
expect 'player [0-9]+ left' 15
partner_join
pmark
await_preport 23 "street list: $car (ours|proxy) .* wreck 1" street list
again=$(psince | row)
[[ $again == *"wreck 1" ]] || fail "car $car is no wreck for the partner that came back: ${again:-not listed}"
late=$(awk -v a="$(place <<<"$mine")" -v b="$(place <<<"$again")" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.2f", sqrt((p[1]-q[1])^2 + (p[2]-q[2])^2 + (p[3]-q[3])^2) }')
expect_value "$late" '<' 1.0
note "wreck: car $car blown at $x $y $z; the partner's copy $gap m off, $late m off after it came back"
shotpair proof-wreck-late
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
