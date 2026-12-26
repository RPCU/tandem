# The pilot walks our real V through the street while another V plays beside it: both sides move, nothing stalls, no save is written
# needs the pilot
# regression: passed in game 2026-12-21 (sweep, instance a)
# shellcheck shell=bash disable=SC2317
ensure host
# Open ground for the routine's waypoints (an 8 m square ahead and to the
# right, a sprint 14 m ahead): PILOT_AT, a fixture or "X Y Z [YAW]", by
# default 6 m east of test-field, where walk-square's square passed in game
# (proof-loss-cover 2026-12-21; street.pilot's header). Not niwaki-plaza: a
# double bench stands 2 to 4 m north-east of its marker. A real
# street recording moves our V beside its own start instead.
at "${PILOT_AT:-$(spot test-field | awk '{ print $1 + 6, $2, $3, $4 }')}"
# A real V walking the streets (recordings/play/street.tplay), else one
# moving with ours 4.2 m to its side (never on its way).
play street --mode mirror --offset 3,-3,0 --body female
expect 'joined \(player [0-9]+' 20
expect 'controller handed to the engine' 20
# Our own V walks, jogs, sprints and crouches by the virtual pad, each
# waypoint checked on the plugin's state (.cache/pilot.log).
pilot street
expect 'pilot: on \(saving locked\)' 5
# (The mock's mirror repeats a state it has said while our V moves: dropped as
# repeats, a third of them. A real partner's are 0 or 1, at its join.)
expect 'player [0-9]+: [0-9]+ states, [0-9]+ dropped' 20
read -r heard dropped <<<"$(since | sed -nE 's/.*player [0-9]+: ([0-9]+) states, ([0-9]+) dropped.*/\1 \2/p' | tail -1)"
note "the mock's states: $heard heard, $dropped dropped"
expect_value "$heard" '>=' 100
expect_value "$((dropped * 2))" '<' "$heard"
# The mock player saw our V move (its states carry our position).
expect_peer 'player [0-9]+' 10
reject 'watchdog: game thread silent'
