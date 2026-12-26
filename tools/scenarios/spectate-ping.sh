# As a guest watching the host: the ping key marks nothing in a cutscene, and what the picture shows while the host's V is elsewhere, with its hint up as long as it does
# shellcheck shell=bash disable=SC2317
# docs/architecture/comms.md, decision 1 (WatchPing.reds); the mock host's
# moments as in spectate-guest.sh.
ensure join
peer host --mode front --body male --story tools/scenarios/spectate-guest.story
expect 'in the session as player' 30
# The cutscene (a).
expect 'spectate: watching through the host.s camera' 30
mark
cmd comms ping
expect 'comms: no ping while our V is parked' 5
reject 'comms: showing ping'
# The dive (b): the picture is the host's, the key marks it.
expect 'spectate: the ping key marks what the host.s picture shows' 25
cmd comms ping
expect 'comms: ping [A-Za-z]+ .*: marked' 5
expect 'comms: showing ping [0-9]+ of ours' 5
expect_peer 'player 2 pinged: mark [0-9]+ kind' 10 # (we are the guest)
shot spectate-ping
# Our own eyes again: the hint goes.
expect 'spectate: the ping key marks nothing of the host.s picture any more' 20
reject 'watchdog: game thread silent'
