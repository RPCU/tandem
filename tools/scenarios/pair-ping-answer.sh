# Two games: the partner pings what our V pinged; both screens show one mark that says the partner is on it; its next press takes that back
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# To look at (the shots): "Here (NAME is on it)" on ours, "NAME: Here (you
# are on it)" on the partner's.
ensure host
partner_join
# Both at the same spot, looking the same way: the two pings within 2 m.
at test-field
pat "$(spot test-field)"
pause 3 # settle: both Vs standing before the look-at is read; no line shows it
mark
pmark
cmd comms ping
expect 'comms: showing ping [0-9]+ of ours' 5
expect_partner 'comms: showing ping [0-9]+ of ' 10
pcmd comms ping
expect_partner 'comms: ping [0-9]+ of [^ ]+: we are on it, registered true' 5
expect 'comms: ping [0-9]+ of ours: [^ ]+ is on it, registered true' 10
shot pair-ping-answer
# Later than the danger window: taken back.
pause 3 # settle: past the 1.5 s in which a second press is a danger; no line shows it
pcmd comms ping
expect_partner 'comms: ping .*: taken back' 5
expect 'comms: ping [0-9]+ of ours: nobody on it' 10
reject 'comms: showing ping [0-9]+ of [^o]'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
