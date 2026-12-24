# Two games: our V (the host's) drives its car at 15 m/s with the partner's V beside it and jumps out; the car's track on both games over the next seconds (it rolls on as a car without a driver, on both screens alike)
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# A hard exit (the exit button at speed, the game's own SpeedExitingEvents)
# rolled on before 2026-12-24 too: these should pass on 0.4.0's code. The
# plain exit of a142's take of 2026-12-23 17:39 (frame 18159: the host left
# its own car by an unmount at 15.6 m/s, the guest beside it; the car stood
# still on the guest's game while it rolled on 45 m on the host's) is
# pair-driver-jumps-out-plain; a lent car's, -lent (vehicle-combat.md, "The
# car rolls on, still ours").
# Both games record the ride (`vehicle ride record`: recordings/ride-*.csv,
# the passenger's "seen" rows, the driver's "local" ones); the pictures at
# 1 s and 3 s show where the car is on each screen.
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
cmd god on
pcmd god on
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_front_right" 10
await_value seated '~' ' seat_front_right ' 15 mounted player "$pid"
pause 2 # settle: the seat's entry over before the drive; no line says it
cmd vehicle ride record 30
expect 'vehicle ride record: 30(\.0+)? s, started' 5
pcmd vehicle ride record 30
expect_partner 'vehicle ride record: 30(\.0+)? s, started' 5
mark
pmark
{
  echo 'limit 40'
  echo 'needs veh == 1'
  echo 'calibrate steer'
  echo 'drive ~0 ~300 speed 16'
  echo 'until speed > 14 timeout 20'
  echo 'press b 0.6'
  echo 'until veh == 0 timeout 12'
} >"$out/driver-jumps.pilot"
pilot "$out/driver-jumps.pilot"
expect 'wheels: our V left vehicle [0-9]+ the hard way \(kind [0-9]+, [0-9.]+ m/s, it rolls on\)' 5
expect_partner 'wheels: player [0-9]+.s car rolls on with nobody at the wheel' 5
pquery rolled0 car player 1
pause 1 # settle: the measurement: the car 1 s after the exit on both screens
shotpair pair-driver-jumps-out-1s
pquery rolled1 car player 1
awk -v a="${rolled0}" -v b="${rolled1}" 'BEGIN { if (split(a, p, " ") < 3 || split(b, q, " ") < 3) exit 1; exit !(sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) > 3) }' ||
  fail "the car stood on the other game after the exit (the partner's copy: ${rolled0} -> ${rolled1})"
pause 2 # settle: the measurement: 3 s after the exit
shotpair pair-driver-jumps-out-3s
pquery pown mounted
expect_value "$pown" '~' ' seat_front_right '
pause 6 # settle: the car at rest on both games before the end
shotpair pair-driver-jumps-out-rest
pcmd vehicle unride
expect_partner 'vehicle ride: out' 10
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
