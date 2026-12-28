# As host, our car driven into a standing car of our own game, at the place and in the way of wheels-shove: how far ours leans, the reference a partner's car is held to
# shellcheck shell=bash disable=SC2317,SC2154
# vehicle-combat.md, "Two players' cars". A measurement: the engine alone, no
# copy and nothing of ours in the hit. The car of the test is `vehicle pillion
# solo RECORD` (any record), across the street 45 m up it, as the mock's.
# To look at: wheels-shove-own-hit: the car knocked aside, ours on its wheels.
ensure host
cmd god on
cmd police off
# no ground: on the lane of jumps-street, 42 m up it, its height by our car there (62.84 at -918.99, 0.022 a metre)
at "-876.49 1907.55 63.45 -90"
cmd vehicle pillion solo Vehicle.v_standard2_archer_hella_player
expect 'vehicle pillion solo: .* spawning \(true\)' 5
at jumps-street
take_car
mark
{
  echo 'limit 40'
  echo 'needs veh == 1'
  echo 'calibrate steer'
  echo 'drive -873.99 1907.55 speed 9'
  # (It has braked by then: at 0.6 for 1.5 s our car stopped short, 2026-12-28.)
  echo 'trigger rt 1 2.5'
  echo 'trigger lt 1 2'
} >"$out/shove.pilot"
$game pilot run "$out/shove.pilot" >"$out/pilot-shove.log" 2>&1 &
driver=$!
expect 'wheels: our car leaned [0-9.]+ degrees at most in 1.5 s after it touched a car of our game' 40
shot wheels-shove-own-hit
wait "$driver" || true
note "$(since | grep -oE 'our car leaned .*' | tr '\n' ';')"
happened "$(since | grep -c 'after it touched a car of our game')" 'hits of ours on a car of our own game'
cmd vehicle pillion solo gone
cmd god off
reject 'watchdog: game thread silent'
