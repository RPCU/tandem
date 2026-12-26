# Two games: our V (the host) waits at a dialogue choice opened while the partner is 60 m off; the partner comes over and sees the choice, leaves and it goes, and it is gone for good once closed
# shellcheck shell=bash disable=SC2317
# needs two games
# story.md, "Dialogue": the hub follows the guest (Dialogue.reds, FollowHub).
ensure host
at test-field
partner_join
pat "$(spot test-field | awk '{ print $1 + 60, $2, $3, $4 }')"
pmark
cmd story hub
expect_partner 'choice: hub not shown \(too far from the host\)' 10
pat "$(spot test-field | awk '{ print $1 + 5, $2, $3, $4 }')"
expect_partner 'choice: hub shown \([0-9]+ options\)' 10
shotpair pair-choice-late
pmark
pat "$(spot test-field | awk '{ print $1 + 60, $2, $3, $4 }')"
expect_partner "choice: we left the host's choice" 10
cmd story hub close
pmark
pat "$(spot test-field | awk '{ print $1 + 5, $2, $3, $4 }')"
pause 3 # nothing is to come: ten looks a second in that time
reject_partner 'choice: hub shown'
reject 'watchdog: game thread silent'
