# As host: the mock player goes down in front of us, our V holds the revive for 10 s (test hold, no key), the mock player gets up
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-28 (#133)
ensure host
allow_fallback 'downed pose' # the mock player sends no downed pose
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --ahead 2 --body female --go-down 18
expect 'joined \(player [0-9]+' 20
# An earlier scenario's revive must not make this fall an "out" (300 s cooldown).
cmd revive fresh
expect 'revive fresh: no recent revive' 5
expect 'puppet [0-9]+: controller handed to the engine' 30
pause 3 # settle: its look and clothes on
body_whole
expect_peer 'our V is down \(--go-down\)' 20
expect 'revive: tandem-peer is down' 5
# The game's own hold prompt on the body, "[Hold F] Revive" with its ring, our
# V turned to it. (The mock player stands while down: it sends our own V's
# pose back; a real game's V sends the pose it lies in.)
aim_at_partner ours tandem-peer
pause 2 # settle: the screenshot shows the game's hold prompt on the body
shot revive-hold-prompt
body_kept 'down'
cmd revive hold
expect 'revive: reviving tandem-peer \(test hold\)' 5
# Our V kneels (the game's own crouch) while it holds the revive.
expect 'revive: our V kneels at the revive' 5
expect_peer 'player 1 starts reviving us' 5
# To look at: the partner's entry, "REVIVING N S", light and larger, clear of
# its name and distance; no name or distance under the marker at the edge.
pause 1 # settle: the hold begun, the entry written
texts_apart name time
shot revive-reviving
expect 'revive: we revived tandem-peer' 15
expect 'revive: our V stands up from the revive' 5
expect_peer 'player 1 revived us' 5
expect_peer 'our V is up \(revived by player 1\)' 5
expect 'revive: tandem-peer is up' 5
body_kept 'up again'
# The partner is up as our game holds it, and our V, the reviver, is alive.
cmd revive report
expect 'revive report: tandem-peer life 0,' 5
query health health
expect_value "$health" '>' 0
reject 'stopped reviving tandem-peer'
happened "$(since | grep -c 'revive: reviving tandem-peer' || true)" 'hold of the revive on a partner down'
reject 'watchdog: game thread silent'
