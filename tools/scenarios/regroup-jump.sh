# The host's V taken far with no travel of its own (a quest's teleport): the guest is offered to join it; a test's teleport is not offered
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-27 (#139)
ensure host
cmd teleport home
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male --regroup-answer no
expect 'joined \(player [0-9]+' 20
# The mock in the session, to hear the quest's offer below.
expect_peer 'in the session: player [0-9]+' 13
# 300 m up and back (god on: the fall is long). A test's teleport is ours:
# nothing offered.
cmd god on
# no ground: 300 m up on purpose, clear of the streets
cmd teleport -915 1879.5 336.3
pause 2 # settle: the jump up applied before the one home (V falls there: no settle line)
cmd teleport home
pause 4 # settle: both test teleports seen by the travel watch, which must offer nothing
reject 'travel: our V was taken'
# The same, as a quest's teleport would: the others are offered to join.
# no ground: 300 m up on purpose, clear of the streets
cmd regroup jump -915 1879.5 336.3
expect 'travel: our V was taken [0-9]+ m with no travel of ours' 10
expect 'travel: (offered everyone to join us|our V taken far, behind its loading screen: offered to everyone) \(offer [0-9]+, reason 3\)' 10
expect_peer 'player 1 offers to join them \(offer [0-9]+, reason 3' 10
expect_peer 'offer [0-9]+ of player 1: declined' 5
settled=$(settled_lines)
cmd teleport home
await_settled ours "$settled" '' '' '' 13 >/dev/null || fail "our V did not settle at home within 13 s"
cmd god off
