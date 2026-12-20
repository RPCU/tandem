# As a guest whose own Dogtown is shut, grouped with a host whose Dogtown is open: ep1_open_world's gates read the host's facts and open Mr. Hands' gigs and the sandbox activities, which wait while the host leads and start as ours apart
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance c)
# docs/architecture/story.md, "Open-world activities" (Dogtown) and "The
# host's world"; core story::Router (a router by its graph), RouterNode
# (tests/story_rules_test.cpp), the catalogue's ep1_active and
# ep1_side_content (tests/hostworld_test.cpp); research story.md §13.168.
# ep1_open_world is a router: its own nodes (its pauses on ep1_active and
# ep1_side_content) run on our frozen game, each phase it starts is its
# own. The mock host's world says both gates open; the test save's own
# Dogtown is shut (a save with it open proves less: noted). Grouped, the
# router's nodes starting the street stories (Mr. Hands' gigs) and the
# sandbox activities are met, and wait (the host's world leads); apart
# (`quest apart`), they run as ours: Mr. Hands' loop and the sandbox start.
# Unattended: every check is read from the log.
# Resource hashes (FNV-1a 64 of the lower-case path, tools/archive/rdar.py
# fnv1a64): ep1_open_world, ep1_street_stories, ep1_sandbox_activities,
# mr_hands_fixers_loop.
router=27f60c3155d87712
streets=4cb0f2d2e839d8ff
sandbox=3c31c404efa4380f
hands=295c158ad5188aca
ensure join host_world=on
# An entry of our story whose people stand near us waits until they stream out.
allow_fallback "host entry"
world_fact own_active ep1_active
world_fact own_dogtown ep1_side_content
[ "${own_dogtown:-0}" = 0 ] || note "the save's own Dogtown is open (ep1_side_content $own_dogtown): the host's facts prove less"
mark
peer host --mode front --body male --host-world "ep1_active=1,ep1_side_content=1"
expect 'in the session as player' 30
expect 'host world: the host.s world applies here now' 20
# Grouped by hand (the test switch): the regions do not move it while in Dogtown.
cmd quest grouped
pause 3
world_fact now_active ep1_active
world_fact now_dogtown ep1_side_content
expect_value "$now_active" = 1
expect_value "$now_dogtown" = 1
# Into Dogtown (openworld-dogtown's spot).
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
# The freeze names each router and start node once a game run: the whole log.
whole() { remote "cd '$dir'; cat '$mark_file'"; }
waitfor() { # PATTERN SECONDS
  local _
  for _ in $(seq $(($2 / 5))); do
    whole | has -aE "$1" && return 0
    pause 5
  done
  return 1
}
waitfor "quest: open-world router phase 0x[0-9a-f]+ \\(resource 0x$router\\) runs its own nodes" 60 ||
  fail "ep1_open_world not met as a router within 60 s"
# Behind ep1_side_content (the host's 1): the street stories' and the
# sandbox's start nodes, classed by what they start.
waitfor "router phase 0x[0-9a-f]+ \\(resource 0x$router\\) node [0-9]+ starts a gig phase \\(resource 0x$streets\\)" 60 ||
  fail "ep1_open_world's gate on ep1_side_content did not open Mr. Hands' gigs on the host's fact within 60 s"
whole | has -aE "router phase 0x[0-9a-f]+ \\(resource 0x$router\\) node [0-9]+ starts an open-world activity phase \\(resource 0x$sandbox\\)" ||
  fail "ep1_open_world did not start the sandbox activities"
! whole | has -aE "quest: freezing story phase 0x[0-9a-f]+ \\(resource 0x$router," ||
  fail "a node of ep1_open_world frozen as the story's"
# Grouped, the host's world leads: our gigs and activities wait.
! whole | has -aE "quest: gig phase 0x[0-9a-f]+ \\(resource 0x$streets\\)" ||
  fail "Mr. Hands' gigs ran on our game while the host's world leads"
# Apart: ours, given back and run.
cmd quest apart
expect 'quest: apart from the host: our gigs run' 5
waitfor "quest: gig phase 0x[0-9a-f]+ \\(resource 0x$streets\\)" 30 ||
  fail "apart, Mr. Hands' gigs (ep1_street_stories) did not start within 30 s"
waitfor "quest: open-world phase keeps running: phase 0x[0-9a-f]+ \\(resource 0x$hands\\)" 30 ||
  fail "apart, Mr. Hands' loop (mr_hands_fixers_loop) did not start within 30 s"
waitfor "quest: open-world activity phase 0x[0-9a-f]+ \\(resource 0x$sandbox\\)" 30 ||
  fail "apart, the sandbox activities did not start within 30 s"
cmd quest grouped
expect 'quest: grouped with the host: our gigs wait' 5
reject 'watchdog: game thread silent'
