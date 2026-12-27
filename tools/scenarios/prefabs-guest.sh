# As a guest: the host's quest prefabs load in our world while grouped, go when apart, come back, and go when the session ends
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-22 (sweep)
# The mock host names a prefab no sector of ours belongs to (an unknown node
# ref: the streaming system answers "unknown" and loads nothing): the path is
# the real one (the handler's mode, the streaming queue), nothing appears.
# The real interiors are checked by hand with two games (below).
ensure join
peer host --mode front --body male --prefabs 7a3d0c5e9b1f2468
expect 'in the session as player' 30
expect 'prefabs: the host.s quests have 1 prefab\(s\) on' 15
expect 'prefabs: 1 of the host.s on, 0 off \(grouped\)' 5
cmd story prefabs
expect 'the host.s set 1, 1 of them ours' 5
# Apart: ours off; grouped again: on again. Each from its own mark: the
# join's own "1 on (grouped)" answered the second, and the leave found
# nothing of ours to turn off (2026-12-01). The report first: a failure's
# log says the host's set and ours.
mark
cmd quest apart
expect 'prefabs: 0 of the host.s on, 1 off \(apart\)' 5
mark
cmd quest grouped
await_report 5 'the host.s set 1, 1 of them ours' story prefabs
expect 'prefabs: 1 of the host.s on, 0 off \(grouped\)' 5
# The host goes: what we loaded goes with it.
mark
pkill -x tandem-peer
expect 'session ended' 60
expect 'prefabs: 0 of the host.s on, 1 off \(leave\)' 20
expect 'save: our story is back as it was' 20
# Our V stood on the test field, in no prefab: not taken back, and no black
# screen left for the scenarios after it (2026-12-27).
pause 2 # settle: the stranded check runs a second after the leave
reject 'stranded: '
shot prefabs-guest-left
reject 'prefabs: .*differ from 2\.5'
reject 'watchdog: game thread silent'
# By hand, two games: the host at The Pickup's All Foods plant or The Heist's
# Konpeki Plaza, the guest beside it: the guest's log says "N of the host's
# on", the interior, its props and doors are there for the guest; after the
# leave they are gone and the guest's own save is untouched.
