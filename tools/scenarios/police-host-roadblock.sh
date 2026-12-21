# As host: a guest wanted at three stars driving in our area gets a roadblock of ours ahead of its car (a police car across the road, its two officers out, hostile to its puppet and not to our V), which stands down with its stars
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instance a)
# Needs roads round V the spawn system can bring a car on (police-host-cars:
# drake-ave). The mock drives circles round our V (--mode drive): the
# roadblock is looked for ahead of its car, at the middle of the level's
# RoadblockadeSpawnRange (police.md, item 10).
# To look at: the car across the road, its officers beside it.
allow_fallback "prop held colliding"
ensure host
cmd police cars on
expect 'police: cars and the AV for the others on' 5
at "${POLICE_AT:-drake-ave}"
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --body female --drive-seconds 100 --heat 3 --heat-at 10 --heat-for 80
expect 'joined \(player [0-9]+' 20
expect 'seated in seat_front_left' 40
expect 'police: player [0-9]+ wanted level 0 -> 3' 30
expect 'police: a place for a roadblock asked ahead of player [0-9]+' 60
expect 'police: roadblock .* asked for player [0-9]+, [0-9.]+ m ahead of it' 30
expect 'police: roadblock .* for player [0-9]+ across the road \([1-9] aboard\)' 40
expect 'police: roadblock for player [0-9]+: [1-9] officer\(s\) out' 30
shot police-host-roadblock
reject 'police: our wanted level [1-5] '
# The guest's stars go: the roadblock stands down and is taken away.
expect 'player [0-9]+: wanted level 0 ' 100
expect 'police: roadblock for player [0-9]+ stands down' 10
expect 'police: roadblock .* for player [0-9]+ (taken away|gone|destroyed)' 40
query wanted wanted
expect_value "$wanted" = 0
reject 'police: our V gets heat'
reject 'watchdog: game thread silent'
