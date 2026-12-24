# As host: the mock player is down and our V goes down too: nobody is up, the session is lost and our game shows the death screen
# runs last
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-22 (sweep)
# Leaves the game on its death screen: run it last, then load a save.
ensure host
allow_fallback 'downed pose' # the mock player sends no downed pose
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --go-down 10
expect 'joined \(player [0-9]+' 20
expect 'revive: tandem-peer is down' 25
cmd revive down
expect 'revive: our V died with nobody up: the session is lost' 10
expect 'session lost: no V is up' 5
expect_peer 'session lost: no V is up' 5
reject 'revive: our V is down'
happened "$(since | grep -c 'revive: tandem-peer is down' || true)" 'partner down as our V went down'
# The death screen stays until a save loads: the game is stopped, and the
# next scenario's ensure starts it again (any order, not only last).
$game stop >/dev/null
