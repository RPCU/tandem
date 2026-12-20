# As host: the mock player drives, linked; our scanner's tag of its car copy (a body only our game has) reaches it as its own car's
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance a)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --body female --drive-seconds 30
expect 'joined \(player [0-9]+' 20
expect 'copy spawning' 30
expect 'seated in seat_front_left' 30
cmd comms tag car
expect "comms: tagging a partner's car copy \(test\)" 5
expect 'comms: tagged the car of player [0-9]+ for the linked' 5
expect_peer 'player 1 tagged the car of player [0-9]+' 10
reject 'a body only this game has'
reject 'watchdog: game thread silent'
