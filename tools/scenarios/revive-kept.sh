# As host: our V in a fist fight (Beat on the Brat's restriction) at its last point with the mock player in the session never goes down: the game keeps it alive for the quest to end the fight
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance a)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
expect 'revive: another player is here: our V goes down instead of dying' 13
cmd revive fresh
expect 'revive fresh: no recent revive' 5
cmd revive kept fight
expect 'revive kept: our V in a fist fight \(test\)' 5
cmd revive floor
expect "revive floor: our V's health to 1 % \(kept by the game: true\)" 5
# The floor is the fight's: nothing of being down.
pause 5 # settle: 5 s at the floor, in which our V must stay up
cmd revive report
expect 'revive report: our V life 0,' 5
reject 'revive: our V is down'
reject 'revive: our V is out'
reject_peer 'player 1 is down'
cmd revive kept off
expect 'revive kept: the fight over, our V.s health back \(test\)' 5
reject 'watchdog: game thread silent'
