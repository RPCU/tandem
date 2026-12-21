# Two games, objectives a guest can read (story-coop.md plan 5): the host's objective counters reach the partner's tracker (its tracked objective said with a counter by test), and the host's set is said again at the partner's join
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# The save's tracked quest is the host's tracked objective (the test
# counter rides on it); an entity pin needs a quest that spawned its NPC,
# which no test save holds: its half is the doctests' (PinFor) until a
# probe on real content.
ensure host
partner_join
mark
pmark
pcmd story state
expect_partner 'story: you [0-9]+, host 1, frozen true, save locked true' 10
cmd story objectives test
expect 'objectives: host, [0-9]+ counters and [0-9]+ pins said, the tracked objective.s counter as 3' 5
sleep 2
pcmd story objectives
expect_partner 'objectives: guest, the host.s tracked objective.s counter 3, the host.s pins [0-9]+, ours [0-9]+' 10
# The tracker shows the host's counter (3/N where the objective has one).
pshot=$(pgame shot story-probe-objective-partner) || fail "no screenshot of the partner"
mkdir -p "$out"
cp "$pshot" "$out/"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
