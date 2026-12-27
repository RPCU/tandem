# A partner's summoned car is seen from its arrival: it drives in on its own (one copy, on its owner's stream), parks where its owner's game has it, is summoned again (the same copy moves), and its owner gets into that copy (no second one)
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instance a)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --body female \
  --summon 5 --summon-again 15 --summon-board 10
# Metres across the ground between our copy ("x y z", test query summons
# at) and where the mock player's own car parked (its last "parked by us
# at (x, y, z)" line): the two games' places of one car.
apart() {
  local mock
  mock=$(grep -E 'summon: our car parked by us at' "$peer_log" | tail -1 |
    sed -E 's/.*at \(([-0-9.]+), ([-0-9.]+), ([-0-9.]+)\).*/\1 \2 \3/')
  [ -n "$mock" ] || fail "the mock player said no parked place"
  awk -v a="$1" -v b="$mock" 'BEGIN { split(a, p, " "); split(b, q, " ");
    printf "%.2f\n", sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2) }'
}
expect_peer 'summon: our car Vehicle\.[A-Za-z0-9_]+ drives in from 50 m' 40
expect "summons: player [0-9]+'s $VEHICLE: copy spawned, driving in" 15
expect "summons: player [0-9]+'s $VEHICLE follows its owner's stream, driving in" 10
# Driving in: the copy is where its owner's stream is drawn, and alone.
await_value lag '<' 1.0 12 summons lag
query copies summons copies
expect_value "$copies" = 1
shot summon-arriving
expect_peer 'summon: our car parked by us' 20
expect "summons: player [0-9]+'s $VEHICLE parked here" 10
# Parked: where its owner's game has it, on both games.
await_value off '<' 1.0 13 summons off
query at summons at
gap=$(apart "$at")
note "parked copy $gap m from the mock player's car"
expect_value "$gap" '<' 1.0
query copies summons copies
expect_value "$copies" = 1
# Arrived: honked and flashed on our copy, once (the game's own arrival).
query arrivals summons arrivals
expect_value "$arrivals" = 1
shot summon-parked
# Summoned again: the same car comes from the other side, the same copy
# moves (a teleport out of the way, then it drives in).
expect_peer 'summon: our car .* drives in from 50 m \(summoned again\)' 30
expect "summons: player [0-9]+'s $VEHICLE follows its owner's stream, driving in" 10
await_value lag '<' 1.0 12 summons lag
# Parked again: the second "parked here" (the first arrival's answered at
# once, the place asked mid-way, 18.8 m short, 2026-11-29).
parked=''
for _ in $(seq 1 20); do
  [ "$(since | grep -cE "summons: player [0-9]+'s $VEHICLE parked here")" -lt 2 ] || parked=1
  [ -z "$parked" ] || break
  sleep 1 # settle: asked again each second until the second "parked here"
done
[ -n "$parked" ] || fail "the copy did not park again within 20 s"
# The mock player's car comes from behind this time, mostly over its own
# player: the puppet staggers, and is ours again after it, never built again
# (#1510). (It missed it on 2026-12-27: nothing to wait for then.)
if since | has -E 'player [0-9]+: our controller gone from its body'; then
  expect 'player [0-9]+: our controller back on its body' 10
fi
pause 3 # settle: the parked copy's place final before it is set against the mock player's (a gap computed here, no query to await)
query at summons at
gap=$(apart "$at")
expect_value "$gap" '<' 1.0
query copies summons copies
expect_value "$copies" = 1
query arrivals summons arrivals
expect_value "$arrivals" = 2
# Its owner gets in: its puppet sits in that copy, none spawns.
expect_peer 'summon: we get in our car' 20
expect "player [0-9]+: drives $VEHICLE, its parked copy" 15
expect 'seated in seat_front_left' 15
await_value seated = yes 12 summons seated
query copies summons copies
expect_value "$copies" = 1
shot summon-boarded
reject 'copy spawning'
reject 'summons: .*no copy could be spawned'
reject 'watchdog: game thread silent'
