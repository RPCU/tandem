# As a guest, the rider of the host's street bike is seen on it: in the saddle by where its hips are, and in the stills as it goes by
# shellcheck shell=bash disable=SC2317,SC2154
# Told "drawn", nobody was on the bike (2026-12-27): its meshes were hidden again
# 0.4 s after. So here: where its hips are, and whether its meshes are hidden (as
# last asked of the engine), 10 s on and later. VEHICLE_RIDDEN: a car's driver.
# To look at (street-rider-seen-1 to -6): somebody on the bike, two each round.
ensure join
host_world - --mode idle --body female --traffic 1 \
  --traffic-vehicle "${VEHICLE_RIDDEN:-Vehicle.v_sportbike1_yaiba_kusanagi}" \
  --npc Character.kab_tyger_claws_biker1_ranged1_saratoga_ma
expect 'in the session as player' 30
expect 'street: vehicle [0-9]+ .* spawning at \(-901\.0+, 1879\.50*,' 30
# Beside its way (a circle of 14 m, 12.6 s round), facing it.
# no ground: the test field, flat, 6 m from where V stands
cmd teleport "-909.0 1879.5 36.3 -90"
expect 'npcs: proxy 50002 drawn in seat_front_left of vehicle [0-9]+ ' 60
for round in 1 2 3; do
  await_value metres '>' 14 15 rider 50002 metres
  await_value metres '<' 11 15 rider 50002 metres
  shot "street-rider-seen-$((round * 2 - 1))"
  shot "street-rider-seen-$((round * 2))"
  # Its hips from its seat: 0.23 m on a bike, 0.21 in a car.
  query saddle rider 50002 saddle
  expect_value "$saddle" '>' 0
  expect_value "$saddle" '<' 0.5
  query hidden rider 50002 hidden
  expect_value "$hidden" = false
done
happened 3 'rounds of a street rider past our V'
reject 'watchdog: game thread silent'
