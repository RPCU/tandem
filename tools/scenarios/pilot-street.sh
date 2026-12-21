# The pilot walks our real V through the street while another V plays beside it: both sides move, nothing stalls, no save is written
# needs the pilot
# shellcheck shell=bash disable=SC2317
ensure host
# Open ground for the routine's waypoints (an 8 m square ahead and to the
# right, a sprint 14 m ahead): PILOT_AT, a fixture or "X Y Z [YAW]", by
# default 6 m east of test-field, where walk-square's square passed in game
# (proof-loss-cover 2026-12-21; street.pilot's header). Not niwaki-plaza: a
# double bench 2 to 4 m north-east of its marker stopped the first walk
# 6.2 m short (2026-12-21, both with the mock V ahead and beside). A real
# street recording moves our V beside its own start instead.
at "${PILOT_AT:-$(spot test-field | awk '{ print $1 + 6, $2, $3, $4 }')}"
# A real V walking the streets (recordings/play/street.tplay), else one
# moving with ours 4.2 m to its side (never on its way).
play street --mode mirror --offset -3,3,0 --body female
expect 'joined \(player [0-9]+' 20
expect 'controller handed to the engine' 20
# Our own V walks, jogs, sprints and crouches by the virtual pad, each
# waypoint checked on the plugin's state (.cache/pilot.log).
pilot street
expect 'pilot: on \(saving locked\)' 5
expect 'player [0-9]+: [0-9]+ states, 0 dropped' 20
# The mock player saw our V move (its states carry our position).
expect_peer 'player [0-9]+' 10
reject 'watchdog: game thread silent'
