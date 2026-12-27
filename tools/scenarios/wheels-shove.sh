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
# (It stands 18 m east of our V, up the street, across it.)
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --vehicle "${RAM_VEHICLE:-Vehicle.v_standard2_archer_hella_player}" --drive-speed 0 --drive-radius 18 --drive-seconds 240 --body female
expect 'joined \(player [0-9]+' 20
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
expect 'seated in seat_front_left' 40
take_car
query stood car player "$pid"
query ours position
{
  echo 'limit 30'
  echo 'needs veh == 1'
  echo 'calibrate steer'
  # (10 m beyond it: `drive` stops steering 6 m short of its place, and our car
  # went past, 2026-12-27.)
  echo "drive $(awk -v a="$ours" -v b="$stood" 'BEGIN { split(a, p, " "); split(b, q, " "); dx = q[1] - p[1]; dy = q[2] - p[2]; d = sqrt(dx * dx + dy * dy) + 0.01; printf "%.2f %.2f", q[1] + 10 * dx / d, q[2] + 10 * dy / d }') speed 9"
  echo 'trigger lt 1 2'
} >"$out/shove.pilot"
mark
$game pilot run "$out/shove.pilot" >"$out/pilot-shove.log" 2>&1 &
driver=$!
expect "vehicles: our car hit player [0-9]+'s (car|bike): it gives way here \([0-9.]+ m/s\)" 30
shot wheels-shove-hit
# How far it went while free, by its own line: asked for at the touch it had
# gone 0.06 m, and 1.03 m half a second later (2026-12-27).
expect 'vehicles: the car we hit is (led|put) back, [0-9.]+ m off' 10
went=$(since | grep -oE 'the car we hit is (led|put) back, [0-9.]+' | grep -oE '[0-9.]+$' | head -1)
wait "$driver" || true
pause 5 # settle: led back (at most 4 s once free for 0.6 s)
query back car player "$pid"
metres() { awk -v a="$1" -v b="$2" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.2f", sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) }'; }
note "the partner's car: $went m off once hit, $(metres "$stood" "$back") m off 5 s later"
expect_value "$went" '>=' 0.1
expect_value "$(metres "$stood" "$back")" '<=' 0.5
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
