# Our ping answered: the mock player pings the same thing, no second mark shows and ours says it is on it
# shellcheck shell=bash disable=SC2317
ensure host
# Facing north, the mock 2 m east (mirror), out of what V looks at.
at test-field
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode mirror --body female --answer-pings
expect 'joined \(player [0-9]+' 20
expect 'puppet [0-9]+: controller handed to the engine' 30
mark
cmd comms ping
expect 'comms: ping .*: marked' 5
expect 'comms: showing ping [0-9]+ of ours' 5
happened "$(since | grep -cE 'comms: ping .*: marked' || true)" 'ping of ours marked for the partner'
expect_peer 'ping: answered mark [0-9]+ of player 1' 10
expect 'comms: ping [0-9]+ of ours: tandem-peer is on it, registered true' 10
# No mark of its own.
reject 'comms: showing ping [0-9]+ of tandem-peer'
# To look at: the label "Here (tandem-peer is on it)".
shot comms-ping-answer
reject 'watchdog: game thread silent'
