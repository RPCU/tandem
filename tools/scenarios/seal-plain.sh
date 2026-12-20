# A guest whose game does not seal: taken unencrypted and said (unsealed), a sealing guest sealed
# shellcheck shell=bash disable=SC2317,SC2154
# session.md, "Encryption and IPv6": the host takes a game that does not
# seal (an older build, or seal = off) and registers it; the mock player
# seals by default, as the game.
ensure host
game_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
# A sealing guest first: sealed, nothing registered.
peer join "$game_ip":27450 --mode front --body male
expect 'joined \(player [0-9]+' 20
expect_peer 'seal: sealed with the host at' 10
reject 'degraded: unsealed is off'
mark
pkill -x tandem-peer
expect 'player [0-9]+ left' 30
# One that does not seal: in the session, unencrypted, said.
expect_degraded unsealed
mark
peer join "$game_ip":27450 --mode front --body male --seal off
expect 'joined \(player [0-9]+' 20
expect "degraded: unsealed is off: .*'s game does not seal" 10
