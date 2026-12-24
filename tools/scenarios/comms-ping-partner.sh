# The ping key on a linked partner's V (the mock player in front of ours): it pings there and the link stays, on both sides; the phone's Hang up is what ends it, and the key then asks again
# shellcheck shell=bash disable=SC2317
ensure host
at test-field
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --ahead 3 --body female --link ask
expect 'joined \(player [0-9]+' 20
expect 'comms: link with tandem-peer: 1 -> 3' 20
expect 'puppet [0-9]+: controller handed to the engine' 30
# 3 m ahead of our V, standing still (--ahead). The turn is the staging's; a
# ping of anything but the partner after it is the key's fault.
aim_at_partner ours tandem-peer
staged
mark
# (As the key outside the scanner, on what V looks at.)
cmd comms ping
expect 'comms: the ping key on tandem-peer \(link 3\): a ping' 5
expect 'comms: ping Here .*: marked' 5
expect 'comms: showing ping [0-9]+ of ours \(Here' 5
expect_peer 'player 1 pinged: mark [0-9]+ kind 1' 10
shot comms-ping-partner
cmd comms report
expect 'comms: link with tandem-peer: 3' 5
reject 'comms: link with tandem-peer: 3 ->'
# The phone's own way out, whatever began the link; the key asks again.
cmd phone call tandem-peer
expect 'comms: hanging up on tandem-peer \(link was 3\)' 10
expect 'comms: link with tandem-peer: 3 -> 2' 10
aim_at_partner ours tandem-peer
cmd comms ping
expect 'comms: the ping key on tandem-peer \(link 2\): a call' 5
expect 'comms: link with tandem-peer: 2 -> 3' 10
reject 'watchdog: game thread silent'
