# As host, our car driven into a partner's car that stands, its V at the wheel: it gives way on our screen, then is led back to where its own game has it
# shellcheck shell=bash disable=SC2317,SC2154
# vehicle-combat.md, "Two players' cars" (TandemVehicleMoves.Ramming): held
# where its driver's game says, it was a wall. The mock player's car stands
# (0 m/s) and never moves for a push, so the copy goes and comes back.
# To look at: wheels-shove-hit: the partner's car knocked aside, its V in it;
# ours slowed by it, not stopped dead, and on its wheels: it rode up on the
# other and leaned 61 degrees for 0.8 s (2026-12-27; from its recording).
ensure host
cmd god on
cmd police off
at jumps-street
# Our car first: called with the partner's there it parked beside that one, 40 m
# up the road, and nudged it as the pilot calibrated (2026-12-28). The partner's
# stands 45 m from where our V is as it joins: from our car.
take_car
# (East of ours, up the street, across it, on the road: as low as V's feet it was
# 0.80 m in it, and thrown up out of it under our car, the 61 degrees.)
# no ground: --drive-road is the road's height for the mock's car, no spot of ours
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --vehicle "${RAM_VEHICLE:-Vehicle.v_standard2_archer_hella_player}" --drive-speed 0 --drive-radius 45 --drive-road -918.99,62.84,0.022 --drive-seconds 240 --body female
expect 'joined \(player [0-9]+' 20
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
expect 'seated in seat_front_left' 40
query from_at position
query stood car player "$pid"
apart=$(awk -v a="$from_at" -v b="$stood" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.0f", sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) }')
note "the partner's car stands $apart m from ours"
expect_value "$apart" '>=' 30
{
  echo 'limit 40'
  echo 'needs veh == 1'
  # (`drive` brakes to a stop 6 m short of its goal, and outside it the pilot
  # has no pedals: aimed at the car, ours stopped 0.3 m from it, 2026-12-28. So
  # first onto its line 22 m before it, then to a goal 15 m beyond.)
  awk -v a="$from_at" -v b="$stood" 'BEGIN { split(a, p, " "); split(b, q, " "); dx = q[1] - p[1]; dy = q[2] - p[2]; d = sqrt(dx * dx + dy * dy) + 0.01; dx /= d; dy /= d
    printf "drive %.2f %.2f within 3 speed 9\ndrive %.2f %.2f speed 9 timeout 12\n", q[1] - 22 * dx, q[2] - 22 * dy, q[1] + 15 * dx, q[2] + 15 * dy }'
} >"$out/shove.pilot"
mark
$game pilot run "$out/shove.pilot" >"$out/pilot-shove.log" 2>&1 &
driver=$!
expect "vehicles: our car hit player [0-9]+'s (car|bike): it gives way here \([0-9.]+ m/s\)" 40
$game pilot stop >/dev/null 2>&1 || true # (it would push on)
shot wheels-shove-hit
# How far it went while free, by its own line: asked for at the touch it had
# gone 0.06 m, and 1.03 m half a second later (2026-12-27).
# (It is not led into our car: with ours in its way it waits, right, 7.3 and 3.4 m off,
# 2026-12-29. Then our V leaves its car, that car goes, and it is led back.)
if ! await 'vehicles: the car we hit is (led|put) back, [0-9.]+ m off' 10 >/dev/null; then
  note "our car stands in its way: taken away"
  wait "$driver" || true
  $game pilot run tools/pilot/routines/leave-car.pilot >"$out/pilot-leave.log" 2>&1 || true
  cmd garage summon other
  expect 'vehicles: the car we hit is (led|put) back, [0-9.]+ m off' 15
fi
went=$(since | grep -oE 'the car we hit is (led|put) back, [0-9.]+' | grep -oE '[0-9.]+$' | head -1)
wait "$driver" || true
pause 5 # settle: led back (at most 4 s once free for 0.6 s)
query back car player "$pid"
metres() { awk -v a="$1" -v b="$2" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.2f", sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) }'; }
expect "wheels: our car leaned [0-9.]+ degrees at most in 1.5 s after it touched player $pid's" 5
note "$(since | grep -oE 'our car leaned .*' | tr '\n' ';')"
# Against a standing car of our own game ours leaned 11.4 degrees at most, 13
# touches at 2.4 to 13.4 m/s (wheels-shove-own, 2026-12-28); 4 more for the road
# and the angle it comes at.
came=$(since | grep -oE "after it touched player $pid's, at [0-9.]+" | grep -oE '[0-9.]+$' | sort -rn | head -1)
expect_value "$came" '>=' 5
# (0.1 s after, the hit alone: 0.2 s after, what it pushes has slowed it too, 9.6 to
# 4.9 to 2.3 m/s, 2026-12-29. A wall left 9 to 12 %, a car of our own game 53 % in
# the one hit measured; 30 is a line between them, chosen.)
# No wall: a car of our own game took 9.6 m/s down to 5.1 (2026-12-28); against
# the partner's ours stopped dead, two frames after the touch.
left=$(since | grep -E "after it touched player $pid's, at $came" | grep -oE '[0-9.]+ m/s left' | grep -oE '^[0-9.]+' | head -1)
note "our car came at $came m/s and had $left m/s 0.1 s after"
expect_value "$left" '>=' "$(awk -v c="$came" 'BEGIN { printf "%.2f", c * 0.3 }')"
leaned=$(since | grep -oE "our car leaned [0-9.]+ degrees at most in 1.5 s after it touched player $pid's" | grep -oE '[0-9]+\.[0-9]+' | grep -vx '1.5' | sort -rn | head -1)
expect_value "$leaned" '<=' 15
note "the partner's car: $went m off once hit, $(metres "$stood" "$back") m off 5 s later"
expect_value "$went" '>=' 0.1
# (Back in its place only once ours is out of it: 5.5 m, IsClear.)
query ours position
if awk -v d="$(metres "$ours" "$stood")" 'BEGIN { exit !(d > 5.5) }'; then
  expect_value "$(metres "$stood" "$back")" '<=' 0.5
else
  note "ours stands in its place ($(metres "$ours" "$stood") m from it): it waits, not judged"
fi
await_value rider '~' ' seat_front_left ' 5 mounted puppet
hits=$(since | grep -c 'vehicles: our car hit player' || true)
note "$hits hit(s) told"
happened "$hits" "hits of ours on a partner's standing car or bike"
cmd god off
lost=$(since | grep -oE 'vehicle [0-9]+ lost its [A-Za-z0-9_]+ here only' | sort | uniq -c | tr '\n' ';' || true)
note "parts knocked off on our screen alone: ${lost:-none}"
reject 'hit something here at ([6-9][0-9]|[0-9]{3,})\.'
reject 'the car we hit read'
reject 'watchdog: game thread silent'
