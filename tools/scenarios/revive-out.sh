# As host: revived once, our V goes down again within 5 minutes: out (no revive), then up beside the mock player once it is out of combat, and stays up when the mock player leaves
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-28 (#133)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --revive 3
expect 'joined \(player [0-9]+' 20
# An earlier scenario's revive must not make this fall an "out" (300 s cooldown).
cmd revive fresh
expect 'revive fresh: no recent revive' 5
query before restrictions
cmd revive down
expect 'revive: our V is down \(revivable\)' 10
expect 'revive: revived by tandem-peer' 20
expect 'revive: our V is up at 40 %' 15
# Up for good (the state machine too) before the next fall.
expect 'revive: up: the state machine is past its death state' 15
# The second fall's lines only: the first revive's "up at 40 %" and "taken
# off" answered for the respawn, the query ran before it (2026-12-06).
mark
cmd revive down
expect 'revive: our V is out \(down again [0-9]+ s after a revive\)' 10
expect_peer 'player 1 is out' 5
expect 'revive: respawn beside tandem-peer \(out of combat\)' 15
expect 'revive: our V is up at 40 %' 15
# Twice down, the menus and phone as before the first fall.
expect 'revive: what our death put on taken off: ' 5
query after restrictions
expect_value "$after" = "$before"
expect_peer 'player 1 is up' 5
expect 'revive: up: the state machine is past its death state' 10
# The partner leaving now must not touch our V: it is up.
pkill -x tandem-peer
expect 'player [0-9]+ left' 15
expect 'revive: nobody else here: our V is no longer kept from dying \(it is up\)' 5
pause 3 # settle: 3 s after the partner left, in which our V (up) must not die
reject 'with our V (down|out): it dies'
reject 'alone and down'
reject 'our V dies: death screen'
reject 'watchdog: game thread silent'
