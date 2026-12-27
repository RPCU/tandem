# As host, our car driven into a partner's car that drives: both take the hit as two cars do, on our screen; its V stays in it, and it is on its own game's way again
# shellcheck shell=bash disable=SC2317,SC2154
# vehicle-combat.md, "Two players' cars" (TandemVehicleMoves.Ramming): a car
# that drives was a wall at speed. The mock player's car goes round at 5 m/s, 18 m
# from where our V first stood, and never swerves for a hit: our car goes
# for where it will be, up to 6 times.
# To look at: wheels-ram-hit: the partner's car knocked off its line, its V
# in it; ours slowed, not thrown back.
ensure host
cmd god on
cmd police off
at jumps-street
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --drive-speed 5 --drive-radius 18 --drive-seconds 240 --body female
expect 'joined \(player [0-9]+' 20
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
expect 'seated in seat_front_left' 40
take_car
hit() { [ "$(since | grep -cE "vehicles: our car hit player $pid's car: it gives way here" || true)" != 0 ]; }
mark
for n in $(seq 1 6); do
  query car1 car player "$pid"
  pause 1 # measure: its way in a second
  query car2 car player "$pid"
  {
    echo 'limit 12'
    echo 'needs veh == 1'
    [ "$n" != 1 ] || echo 'calibrate steer'
    # Where it is in 3 s, near enough on a circle of 18 m.
    echo "drive $(awk -v a="$car1" -v b="$car2" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.2f %.2f", q[1] + 3 * (q[1] - p[1]), q[2] + 3 * (q[2] - p[2]) }') speed 9"
    echo 'trigger lt 1 1'
  } >"$out/ram-$n.pilot"
  $game pilot run "$out/ram-$n.pilot" >"$out/pilot-ram-$n.log" 2>&1 || true
  if hit; then break; fi
done
hit || fail "our car did not meet the partner's in $n tries: nothing to judge"
shot wheels-ram-hit
pause 5 # settle: led back (at most 4 s once free for 0.6 s)
note "$(since | grep -oE "vehicles: our car hit player .*" | head -3 | tr '\n' ';')"
await_value rider '~' ' seat_front_left ' 5 mounted puppet
await_report 5 'vehicle moves: ' vehicle moves
happened "$(since | grep -c "vehicles: our car hit player $pid's car")" "hits of ours on a partner's driving car"
cmd god off
reject 'vehicle [0-9]+ blows up'
reject 'watchdog: game thread silent'
