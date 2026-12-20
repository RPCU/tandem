# As a guest in Dogtown: Phantom Liberty's open world follows the city's rules: its communities, vendors, Mr. Hands' calls and gate run on our frozen game, its sandbox activities (airdrops, car deliveries) and world encounters wait while grouped, its activity pins are counted with the NCPD scanner's
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance c)
# docs/architecture/story.md, "Open-world activities"; core
# openworld::ClassOf, IsActivityPin (tests/openworld_test.cpp). Our V is
# taken into Dogtown (as strand-dogtown does) while grouped with the mock
# host; the freeze names each Dogtown root it meets by its resource hash:
# none may be frozen as the story's. Unattended: every check is read from the log.
# The test save's Dogtown is shut (ep1_side_content 0) and is left so: its
# community and gate start whatever the story's progress, behind Dogtown's
# unfreezing trigger, from ep1_open_world (a router by its graph:
# story::Router; research story.md §13.168); its gigs and activities wait
# for the gate's fact (the host's world opening it: openworld-dogtown-host).
# Entering Dogtown, ep1_open_world's phase nodes for them run: each is the
# phase it starts (story::RouterNode), so it runs and its phase is met.
# Their resource hashes (FNV-1a 64 of the lower-case path, as
# tools/archive/rdar.py fnv1a64): ep1_community, ep1_vendors,
# mr_hands_fixers_loop, combat_zone_gate; ep1_sandbox_activities,
# ep1_world_encounters.
world='2b2e5522c68b5d4b|a852c50223e45907|295c158ad5188aca|2562eb58e01ef984'
activity='3c31c404efa4380f|715e3e1cc97d2db'
ensure join
mark
peer host --mode front --body male
expect 'in the session as player' 30
expect 'story: joining the host.s story' 20
expect 'openworld: our NCPD activities wait: the host.s world leads here' 15
# Into Dogtown (strand-dogtown's spot: a Dogtown fast-travel point our save
# knows, else DOGTOWN_AT, else find-dogtown's, else the fixture).
dogtown_at=${DOGTOWN_AT:-$(awk '$1 == "dogtown" { print $2, $3, $4 }' "$cache/spots.txt" 2>/dev/null | tail -1)}
[ -n "$dogtown_at" ] || dogtown_at=$(awk '$1 == "dogtown" { print $2, $3, $4 }' tools/scenarios/fixtures.txt)
silent=$(watchdog_lines 'silent|paused')
back=$(watchdog_lines back)
from=$(settled_lines)
# shellcheck disable=SC2086 # (dogtown_at: three words)
query point strand dogtown $dogtown_at
[ "$point" != none ] || fail "no Dogtown spot: run find-dogtown (tools/scenario.sh find-dogtown) first"
await_settled ours "$from" '' '' '' 90 >/dev/null || fail "our V did not settle in Dogtown within 90 s"
past_loading "$silent" "$back"
query in_where strand where
expect_value "$in_where" '~' 'dogtown true'
# Dogtown's open world met by the freeze: kept running (its own roots), its
# activities classed as the leader's; never one of them frozen as story.
# The freeze names a root once a game run: the whole log is read.
whole() { remote "cd '$dir'; cat '$mark_file'"; }
met=''
for _ in $(seq 12); do
  if whole | has -aE "quest: open-world phase keeps running: phase 0x[0-9a-f]+ \\(resource 0x($world)\\)"; then
    met=yes
    break
  fi
  pause 5
done
if [ -z "$met" ]; then
  # ep1_open_world's node starting the community or the gate, classed by it.
  if whole | has -aE "quest: open-world router phase 0x[0-9a-f]+ \\(resource 0x27f60c3155d87712\\) node [0-9]+ starts an open-world phase \\(resource 0x($world)\\)"; then
    fail "ep1_open_world started Dogtown's community or gate, yet no Dogtown open-world root met as running within 60 s"
  fi
  fail "no Dogtown open-world root (community, vendors, Mr. Hands' calls, gate) met as running within 60 s, nor ep1_open_world starting one"
fi
! whole | has -aE "quest: freezing story phase 0x[0-9a-f]+ \\(resource 0x($world|$activity)," ||
  fail "a Dogtown open-world root frozen as the story's"
if whole | has -aE "quest: open-world activity phase 0x[0-9a-f]+ \\(resource 0x($activity)\\)"; then
  note "a Dogtown activity phase met: it waits while grouped"
fi
# Its activity pins on our map, counted with the NCPD scanner's.
cmd story activities
expect 'openworld: [0-9]+ of them Dogtown.s' 10
note "$(since | grep -oE 'openworld: [0-9]+ of them Dogtown.s' | tail -1)"
reject 'openworld: setting a map pin.s phase faulted'
reject 'watchdog: game thread silent'
