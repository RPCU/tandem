# As host: our V is out and no spot beside the mock player fits (a test: as with no navmesh there): it gets up at the nearest ripperdoc its map shows (by the pin's type, story-coop.md inventory 9) at once instead of waiting, on the navmesh by the pin
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instances a and c)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body female
expect 'joined \(player [0-9]+' 20
expect 'revive: another player is here: our V goes down instead of dying' 13
cmd revive fresh
expect 'revive fresh: no recent revive' 5
cmd revive nospot
expect 'revive nospot: no spot beside a partner fits' 5
cmd revive out
expect 'revive: our V is out \(a test\)' 10
expect_peer 'player 1 is out' 5
expect 'revive: no spot to get up at beside tandem-peer \(a test\)' 15
expect 'revive: [0-9]+ ripperdoc pin\(s\) on our map, the nearest shown [0-9.]+ m away' 5
expect 'revive: respawn at a ripperdoc of our map .* \(out of combat\)' 5
expect 'revive: there, the loading screen ended' 60
# The pin's place is a floor to stand on, or the navmesh within 3 m is.
expect "revive: on the ripperdoc's floor, [0-9.]+ m from its pin" 5
expect 'coop notice: Patched up at a ripperdoc' 5
expect 'revive: our V is up at 40 %' 15
expect 'revive: up: the state machine is past its death state' 10
expect_peer 'player 1 is up' 10
cmd revive nospot off
expect 'revive nospot: the real spots' 5
reject 'at its last spot on foot'
reject 'no end of the loading screen'
# The respawn's loading screen stalls the game thread (the watchdog says so,
# then that it is back): only what comes after it.
mark
pause 3 # settle: 3 s past the loading screen, in which the game thread must not go silent
reject 'watchdog: game thread silent'
