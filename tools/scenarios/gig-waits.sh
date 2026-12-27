# As a guest: a gig of our own under way that the host has not done waits as the host walks up to us, and we are told before our games link; told again at the next approach
# shellcheck shell=bash disable=SC2317
# docs/architecture/regions.md, "Gigs: grouped or apart, and holding a
# region" (GigNotes.reds, core own::GigNear). The gig is a test's (story own
# gig on).
ensure join quest_freeze=on
peer host --mode region --region-far 400 --region-walk-at 30 --region-leave-at 75 --region-speed 20 --region-npcs 1 --body male
expect 'in the session as player' 30
expect 'quest: own quests frozen' 20
expect 'story: apart from the host' 20
cmd story own gig on
expect 'own: test: a gig of ours under way here' 5
reject 'coop notice: .*\[Gig-'
expect_peer 'own gig: player [0-9]+ quest 1$' 10
# The host walks up: told first, then linked and its world leads.
expect 'coop notice: .*\[Gig-OursWaits\]' 60
expect 'quest: grouped with the host: our gigs wait' 30
shot gig-waits
# It walks off: ours again.
expect 'quest: apart from the host: our gigs run' 90
reject 'own: a gig of ours the host has done'
reject 'watchdog: game thread silent'
