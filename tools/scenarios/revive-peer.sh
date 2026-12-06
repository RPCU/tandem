# As host with the mock player up: our V goes down (no death screen), the mock player revives it, it gets up at 40 %
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-28 (#133)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female --revive 3
expect 'joined \(player [0-9]+' 20
expect 'revive: another player is here: our V goes down instead of dying' 20
# An earlier scenario's revive must not make this fall an "out" (300 s cooldown).
cmd revive fresh
expect 'revive fresh: no recent revive' 5
# What blocks the menus and phone before the fall (the save may hold some).
query before restrictions
cmd revive down
expect 'revive: our V is down \(revivable\)' 10
expect 'our V: life 1' 5
query down health
# A downed V sees the world from where it lies: the death screen's fade to
# black is held off (to look at: no black screen, the partner in view, the
# "You are down" notice; whether the mouse still looks around).
expect 'revive: downed view: the world stays on screen' 5
shot revive-downed-view
expect_peer 'player 1 is down' 10
expect_peer 'reviving player 1' 10
expect 'revive: tandem-peer is reviving us' 5
expect_peer 'revived player 1' 15
expect 'revive: revived by tandem-peer' 5
expect 'revive: our V is up at 40 %' 15
# The death's menu and phone blocks taken off again, the save's own kept.
expect 'revive: what our death put on taken off: ' 5
query after restrictions
expect_value "$after" = "$before"
# Up from the health floor, as the game holds it.
query up health
expect_changed "$down" "$up" up
expect_value "$up" '>=' 35
expect_peer 'player 1 is up' 5
cmd revive report
expect 'revive report: our V life 0' 5
reject 'our V dies: death screen'
expect 'revive: up: the state machine is past its death state' 10
reject 'watchdog: game thread silent'
