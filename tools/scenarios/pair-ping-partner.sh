# Two games, linked: each presses the ping key on the other's V in turn; the ping shows on both screens and the link stays on both
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# To look at (the shots): the mark "Here" at the partner's feet, both party
# entries still under the health bars.
ensure host
at test-field
partner_join
# 4 m in front of our V, facing it.
pat "$(spot test-field | awk '{ print $1, $2 + 4, $3, $4 + 180 }')"
expect 'comms: link with [^ ]+: [0-2] -> 3' 20
pause 3 # settle: the partner's puppet at its spot on our screen; no line shows it
aim_at_partner ours
aim_at_partner partner
staged
mark
pmark
cmd comms ping
expect 'comms: the ping key on [^ ]+ \(link 3\): a ping' 5
expect 'comms: ping Here .*: marked' 5
expect_partner 'comms: showing ping [0-9]+ of [^ ]+ \(Here' 10
shot pair-ping-partner-ours
pcmd comms ping
expect_partner 'comms: the ping key on [^ ]+ \(link 3\): a ping' 5
expect 'comms: showing ping [0-9]+ of [^ ]+ \(Here' 10
cmd comms report
pcmd comms report
expect 'comms: link with [^ ]+: 3$' 5
expect_partner 'comms: link with [^ ]+: 3$' 5
reject 'comms: link with [^ ]+: 3 ->'
reject_partner 'comms: link with [^ ]+: 3 ->'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
