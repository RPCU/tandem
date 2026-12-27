# As host: a guest in the middle of a gig of its own walks up to us; we are told which and that it stops, before our games link; its word of one we have done is heard too
# shellcheck shell=bash disable=SC2317
# docs/architecture/regions.md, "Gigs: grouped or apart, and holding a
# region" (GigNotes.reds HostTick, proto::OwnGig). The quests are no quest of
# ours: "A quest" for a title.
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode region --region-far 400 --region-walk-at 20 --region-leave-at 60 --region-speed 20 --region-npcs 1 --body male --own-gig 4242@5 --own-gig 4243+@45
expect 'own gig: player [0-9]+ quest 4242$' 30
expect 'coop notice: tandem-peer is in the middle of a gig, .*\[Gig-TheirsWaits\]' 60
shot gig-partner
# Another, which it says we have done.
expect 'own gig: player [0-9]+ quest 4243, it goes on beside us' 60
reject 'watchdog: game thread silent'
