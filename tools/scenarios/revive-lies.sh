# A downed partner no pose shows lying lies in a workspot (the test choice, revive lie on), revived and up again it is whole: clothes, head, arms
# shellcheck shell=bash disable=SC2317,SC2154
ensure host
# (The mock player sends our own V's pose back, upright: its puppet lies in a
# workspot 2 s after its fall. This run passed: the choice becomes the default.)
allow_fallback 'downed pose'
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --ahead 5 --body female --go-down 18
expect 'joined \(player [0-9]+' 20
# An earlier scenario's revive must not make this fall an "out" (300 s cooldown).
cmd revive fresh
expect 'revive fresh: no recent revive' 5
cmd revive lie on
expect 'revive lie: a downed partner no pose shows lying lies in a workspot' 5
expect 'puppet [0-9]+: controller handed to the engine' 30
pause 3 # settle: its look and clothes on
body_stands 'before'
body_whole
shot revive-lies-before
expect_peer 'our V is down \(--go-down\)' 20
expect 'revive: tandem-peer is down' 5
expect "revive: tandem-peer.s puppet lies down in a workspot" 8
# Its hands emptied first: no gun of its own left on the ground to take.
expect 'player [0-9]+: holds none / none \(true\)' 5
expect 'revive: downed puppet [0-9]+ in workspot' 5
pause 3 # settle: it has lain down before the picture
# From 5 m, nothing of ours before it. To look at: the partner lies on the
# ground, dressed, head and arms there, no gun beside it.
aim_at_partner ours tandem-peer
pause 1 # settle: the view still before the picture
shot revive-lies-far
body_lies 'down'
body_kept 'lying'
# Beside it: the game's own prompt on the lying body, "[Hold F] Revive".
cmd prompts face
expect 'prompts face: our V [0-9.]+ m from player [0-9]+.s puppet' 5
aim_at_partner ours tandem-peer
pause 2 # settle: the prompt drawn before the picture
shot revive-lies-prompt
query path prompt
expect_value "$path" '~' '^game shown layer on active true shown true choice revive '
# The real key (33: F) held on it, past the 10 s.
$game hold 13 33 >/dev/null &
expect 'prompts: revive pressed on tandem-peer: the game.s choice event' 5
expect 'revive: reviving tandem-peer.?$' 5
# Our V kneels (the game's own crouch) while it holds the revive.
expect 'revive: our V kneels at the revive' 5
expect_peer 'player 1 starts reviving us' 5
# To look at: the partner's entry, "REVIVING N S", light and larger, clear of
# its name and distance; no name or distance under the marker at the edge.
texts_apart name time
shot revive-lies-reviving
body_lies 'while revived'
expect 'revive: we revived tandem-peer' 15
expect 'revive: our V stands up from the revive' 5
expect_peer 'player 1 revived us' 5
expect_peer 'our V is up \(revived by player 1\)' 5
expect 'revive: tandem-peer is up' 5
expect "revive: tandem-peer.s puppet is given back to their poses \(life 0\)" 5
pause 3 # settle: it has got up
aim_at_partner ours tandem-peer
shot revive-lies-after
body_stands 'up again'
body_kept 'up again'
# The partner is up as our game holds it, and our V, the reviver, is alive.
cmd revive report
expect 'revive report: tandem-peer life 0,' 5
query health health
expect_value "$health" '>' 0
reject 'stopped reviving tandem-peer'
# Its hands were empty when it lay down: nothing fell.
reject 'loot: .* puppet let fall is a copy'
reject 'watchdog: game thread silent'
