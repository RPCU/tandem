# As a guest: the host's moment flies off in an AV (no trunk body slot): watched behind the curtain, our V placed at the AV's own seat slot, back beside it at the end
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# scripted-moments.md, "A second V in a full quest vehicle": an AV, a bike
# and the Basilisk have no trunk_body occupant slot (research §13.410), so
# a watching guest's V is not mounted (no failed mount first): it is placed
# four times a second at the copy's first seat slot (story::CarryWay), a
# fallback declared below. The mock drives the Excalibur on the ground, in
# a circle round our V (spectate-ride's moment and camera).
allow_fallback 'carried by placement'
ensure join
peer host --mode drive --drive-radius 35 --body male --vehicle Vehicle.av_rayfield_excalibur --story tools/scenarios/spectate-ride.story
expect 'in the session as player' 30
expect 'spectate: watching .*our V parked: \(c\) the host.s V taken beyond our reach' 15
expect 'spectate: our V carried along in the host.s vehicle' 15
expect 'spectate: the host.s vehicle copy: it has no trunk body slot .*; our V placed at its seat_back_left slot four times a second' 5
reject 'spectate: the host.s vehicle copy has a free trunk body slot'
expect 'spectate: our own V again \(the reason is over: \(c\)' 30
expect 'spectate: our V off the host.s vehicle' 5
expect 'curtain: lifted' 5
reject 'curtain: black too long'
reject 'watchdog: game thread silent'
# By hand: while watched, the guest's own V (hidden) stays inside the AV's
# cabin, never falling behind it; at the end it stands beside the AV.
