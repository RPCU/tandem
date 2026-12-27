# As host, our car driven into a partner's car that stands, its V at the wheel: it gives way on our screen, then is led back to where its own game has it
# shellcheck shell=bash disable=SC2317,SC2154
# vehicle-combat.md, "Two players' cars" (TandemVehicleMoves.Shove): held
# where its owner says, it was a wall. The mock player's car stands (0 m/s)
# and never moves for a push, so the copy goes and comes back.
# To look at: wheels-shove-hit: the partner's car knocked aside, its V in it.
ensure host
cmd god on
cmd police off
at jumps-street
# (It stands 18 m east of our V, up the street, across it.)
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode drive --drive-speed 0 --drive-radius 18 --drive-seconds 240 --body female
expect 'joined \(player [0-9]+' 20
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
expect 'seated in seat_front_left' 40
take_car
query stood car player "$pid"
{
  echo 'limit 30'
  echo 'needs veh == 1'
  echo 'calibrate steer'
  echo "drive $(awk '{ print $1, $2 }' <<<"$stood") speed 9"
  echo 'trigger lt 1 2'
} >"$out/shove.pilot"
mark
$game pilot run "$out/shove.pilot" >"$out/pilot-shove.log" 2>&1 &
driver=$!
expect "wheels: our car pushed player [0-9]+'s car at [0-9.]+ m/s" 30
expect "vehicles: a partner's standing car takes our push here \([0-9.]+ m/s\)" 3
query hit car player "$pid"
shot wheels-shove-hit
wait "$driver" || true
pause 3 # settle: led back (1.5 s after the push)
query back car player "$pid"
metres() { awk -v a="$1" -v b="$2" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.2f", sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) }'; }
note "the partner's car: $(metres "$stood" "$hit") m off as it was hit, $(metres "$stood" "$back") m off 3 s later"
expect_value "$(metres "$stood" "$hit")" '>=' 0.1
expect_value "$(metres "$stood" "$back")" '<=' 0.5
await_value rider '~' ' seat_front_left ' 5 mounted puppet
happened 1 "a partner's standing car pushed by ours"
cmd god off
reject 'watchdog: game thread silent'
