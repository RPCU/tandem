# As a guest: a gig of our own under way that the host has done goes on as the host walks up to us (our game holds the region, our world leads), and we are told; once it is over the host's world leads again
# shellcheck shell=bash disable=SC2317
# docs/architecture/regions.md, "Gigs: grouped or apart, and holding a
# region" (OwnContent.reds HoldForGig, core own::GigHold). The gig is a
# test's (story own gig theirs): no save has one under way for sure.
ensure join quest_freeze=on
peer host --mode region --region-far 400 --region-walk-at 30 --region-speed 20 --region-npcs 1 --body male
expect 'in the session as player' 30
expect 'quest: own quests frozen' 20
expect 'story: apart from the host' 20
cmd story own gig theirs
expect 'own: a gig of ours the host has done is under way here: the region is ours' 5
mark
# The host walks up: linked, and our gigs still ours.
expect 'coop notice: .*\[Gig-OursGoesOn\]' 60
expect 'regions: linked with player 1' 30
pause 8 # settle: the lead is asked every 3 s
reject 'story: grouped with the host'
reject 'quest: grouped with the host: our gigs wait'
# Over: its last nodes run for 20 s, then the host's world leads.
cmd story own gig off
expect 'own: no such gig of ours here any more' 40
expect 'quest: grouped with the host: our gigs wait' 15
reject 'watchdog: game thread silent'
