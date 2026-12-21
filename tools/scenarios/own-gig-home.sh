# Alone in our own world, every gig told as done apart (as a ledger whose gigs stand here tells it): the quest node hook learns the street stories' root phase, refuses each gig phase it meets at the path read from the game's files (its resource confirmed) and nothing else; the ledger's set back, nothing is refused
# shellcheck shell=bash disable=SC2317,SC2154
# docs/architecture/progression.md, "The graph position" (core
# own::ApartGigs, engine/quests.cpp ApartRefuses). A district's gig phases
# run only while our V is in that district (its unfreezing trigger): the
# save needs a gig offered or under way where our V stands, else no gig
# phase is met (said). The quest trace's phase lines are the record of the
# paths the game uses, beside the hook's own lines.
ensure host
mark
cmd quest trace on
expect 'quest trace: on' 5
cmd story own apart all
expect 'own: test: [1-9][0-9]* of [0-9]+ gig\(s\) told as done apart' 10
# The street stories' root phase runs nodes all the time (its pause
# conditions): its path is learnt from its resource.
expect 'quest: gigs done apart: their root phase \(resource 0x[0-9a-f]+\) is at path [0-9.]+' 60
gig='quest: gig sts_[a-z0-9_]+ done apart stands here: its phase \(resource 0x[0-9a-f]+, .*\) is refused from path [0-9.]+ on'
await "$gig" 60 >/dev/null ||
  fail "no gig phase met near our V in 60 s (a save with a gig offered where our V stands is needed): $(since | grep -E 'quest trace: phase .* resource' | tail -3 | sed 's/.*quest trace: //' | tr '\n' '|' | cut -c1-300)"
note "refused: $(since | grep -oE 'quest: gig sts_[a-z0-9_]+ done apart stands here' | sort -u | awk '{ print $3 }' | tr '\n' ' ')"
# The game's graph is the files': no phase at a gig's path of another resource.
reject 'quest: gig .* done apart: the phase at its path'
cmd story own
expect 'gigs done apart: [0-9]+ standing here, [1-9] root\(s\) met, [1-9][0-9]* phase\(s\) refused' 10
cmd story own apart off
expect 'own: test: the ledger.s gigs done apart again' 5
cmd quest trace off
expect 'quest trace: off' 5
reject 'own content partly done'
reject 'watchdog: game thread silent'
# The refused signals are dropped for good: the world as our save has it
# again for the next scenario (a test game never saves).
mark
cmd test reload
expect 'campaign: a world loaded' 120
