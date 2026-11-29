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
# Into Dogtown (a guest rides in with the host; here a teleport of the test).
query point strand dogtown
expect_value "$point" '~' '^[0-9]+$'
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
