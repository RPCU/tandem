# Alone in our own world, every gig told as done apart (as a ledger whose gigs stand here tells it): the running phases' tree gives the street stories' root phase at once, each gig phase running or met later at the path read from the game's files (its resource confirmed) is refused and nothing else; the ledger's set back, nothing is refused
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instance a)
# docs/architecture/progression.md, "The graph position" (core
# own::ApartGigs, engine/quests.cpp RunningPhases and ApartRefuses). The
# tree is read when the gigs are told: the root's line and the count at
# once (a gig root idles for minutes: research story.md §13.422). A gig
# phase not running then is refused when one of its nodes runs: the save
# needs a gig offered or under way, else none is found (said). The quest
# trace's phase lines are the record of the paths the game uses.
ensure host
mark
cmd quest trace on
expect 'quest trace: on' 5
cmd story own apart all
expect 'own: test: ([1-9][0-9]*) of \1 gig\(s\) told as done apart' 10
# The running phases' tree: the root found where the files have it.
reject 'the running quest phases are not laid out as on 2.51'
expect 'quest: gigs done apart: their root phase \(resource 0x17e63a3da6822054\) is at path 0\.2\.82\.3\.19\.2' 10
expect 'quest: gigs done apart: [1-9][0-9]* running phase\(s\) read, [1-9] gig root\(s\) known, [0-9]+ gig phase\(s\) found running' 10
gig='quest: gig sts_[a-z0-9_]+ done apart stands here: its phase \(resource 0x[0-9a-f]+, .*\) is refused from path [0-9.]+ on'
await "$gig" 60 >/dev/null ||
  fail "no gig phase running when told nor met in 60 s (a save with a gig offered or under way is needed): $(since | grep -E 'quest trace: phase .* resource' | tail -3 | sed 's/.*quest trace: //' | tr '\n' '|' | cut -c1-300)"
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
expect 'playing' 60 # (till here it ends in a loading screen: a crash in it would pass)
