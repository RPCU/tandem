# A guest left in Dogtown, its own story's gate shut (host_world off: no trip home), leaves: its V is taken back to where it joined from, behind the loading screen, and told why
# shellcheck shell=bash disable=SC2317,SC2154
# docs/architecture/story.md, "Stranded at the leave"; core gates::Stranded,
# gates::Back (tests/prefabs_test.cpp). Unattended: every check is read from
# the log.
ensure join
world_fact dogtown ep1_side_content
expect_value "$dogtown" = 0
mark
peer host --mode front --body male
expect 'in the session as player' 30
expect 'story: joining the host.s story' 20
query joined_where strand where
expect_value "$joined_where" '~' 'dogtown false'
# Into Dogtown (a guest rides in with the host; here a teleport of the
# test): a Dogtown fast-travel point our save knows, else DOGTOWN_AT ("X Y
# Z"), else the spot find-dogtown kept for this game ($cache/spots.txt),
# else the fixture `dogtown` (fixtures.txt).
dogtown_at=${DOGTOWN_AT:-$(awk '$1 == "dogtown" { print $2, $3, $4 }' "$cache/spots.txt" 2>/dev/null | tail -1)}
[ -n "$dogtown_at" ] || dogtown_at=$(awk '$1 == "dogtown" { print $2, $3, $4 }' tools/scenarios/fixtures.txt)
# shellcheck disable=SC2086 # (dogtown_at: three words)
query point strand dogtown $dogtown_at
[ "$point" != none ] || fail "no Dogtown spot: the save knows no Dogtown fast-travel point, and DOGTOWN_AT, $cache/spots.txt and fixtures.txt none: run find-dogtown (tools/scenario.sh find-dogtown) first"
expect_value "$point" '~' '^([0-9]+|at .+)$'
pause 10
query in_where strand where
expect_value "$in_where" '~' 'dogtown true'
# The host goes: our story's Dogtown is shut, so back where we joined from.
mark
pkill -x tandem-peer
expect 'session ended' 60
expect 'stranded: our V was past a gate our story keeps shut: back where it joined from' 15
expect 'coop notice: .*\[Strand-Back\]' 5
pause 10
query back_where strand where
expect_value "$back_where" '~' 'dogtown false'
reject 'watchdog: game thread silent for [0-9]+ s \(crashed'
