# As host: down with a partner who never revives it, our V gives up after 120 s: out, then up beside the mock player
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance a)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
cmd revive fresh
expect 'revive fresh: no recent revive' 5
cmd revive down
expect 'revive: our V is down \(revivable\)' 10
pause 105
# Not before its 120 s.
reject 'revive: our V is out \(down'
expect 'revive: our V is out \(down 1[2-9][0-9] s, nobody revived it\)' 30
expect_peer 'player 1 is out' 5
expect 'revive: respawn beside tandem-peer' 15
expect 'revive: our V is up at 40 %' 15
expect 'revive: up: the state machine is past its death state' 15
reject 'our V dies: death screen'
reject 'watchdog: game thread silent'
