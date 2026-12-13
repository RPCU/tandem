# Out of the mirror, the ripperdoc or the wardrobe our look is sent again; unchanged, nobody redresses the puppet (in game: open and close the mirror by hand)
# by hand: a person in game does what its notes say (tools/sweep.sh leaves it out)
# shellcheck shell=bash disable=SC2317
ensure host
cmd teleport home
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male --look echo
expect 'joined \(player [0-9]+' 20
expect 'our look sent' 20
note 'open the bathroom mirror, change the hair, accept: the mock player logs a second look'
expect 'activities: in mirror' 120
expect 'activities: out of mirror' 120
expect 'our look sent' 10
# The mock player echoes our look: its puppet's keys changed. Never the new
# hair over the old one: a new body, dressed once.
expect 'their look changed: its body built again' 20
expect 'their look \([0-9]+ keys scheduled' 30
note 'look at the mock player: one hair (the new one), one face, no doubled or flickering part'
