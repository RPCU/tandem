# Two games: the partner's V (the guest's) drives its car at 15 m/s with our V (the host's) beside it and jumps out; the car's track on both games over the next seconds (it rolls on as a car without a driver, on both screens alike)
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
# Our V there first (it rides in the partner's car, whose copy must be
# in our world when `vehicle ride` asks for it), then the partner.
at jumps-street
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
cmd god on
pcmd god on
# Staged on a street straight for 300 m ahead of the fixture jumps-street
# (fixtures.txt, its yaw the street's way): the drive and the roll stay on
# the road.
# (6 m ahead of our V along the street, not in its place.)
pat "$(spot jumps-street | awk '{ a = $4 * atan2(1, 1) / 45; printf "%.2f %.2f %.2f %s", $1 - 6 * sin(a), $2 + 6 * cos(a), $3, $4 }')"
take_car partner
await_value hdriver '~' ' seat_front_left ' 30 mounted player "$pid"
cmd vehicle ride
expect "vehicle ride: in player $pid's car, seat seat_front_right" 10
await_pvalue seated '~' ' seat_front_right ' 15 mounted player 1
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
  echo "drive $(spot jumps-street | awk '{ a = $4 * atan2(1, 1) / 45; printf "%.1f %.1f", $1 - 300 * sin(a), $2 + 300 * cos(a) }') speed 16"
  echo 'until speed > 14 timeout 20'
  echo 'press b 0.6'
  echo 'until veh == 0 timeout 12'
} >"$out/driver-jumps.pilot"
pgame pilot run "$out/driver-jumps.pilot" >"$out/pilot-partner-jumps.log" 2>&1 ||
  fail "the partner's pilot did not pass ($out/pilot-partner-jumps.log)"
expect_partner 'wheels: our V left vehicle [0-9]+ the hard way \(kind [0-9]+, [0-9.]+ m/s, it rolls on\)' 5
expect 'wheels: player [0-9]+.s car rolls on with nobody at the wheel' 5
query rolled0 car player "$pid"
pause 1 # settle: the measurement: the car 1 s after the exit on both screens
shotpair pair-driver-jumps-out-guest-1s
query rolled1 car player "$pid"
awk -v a="${rolled0}" -v b="${rolled1}" 'BEGIN { if (split(a, p, " ") < 3 || split(b, q, " ") < 3) exit 1; exit !(sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) > 3) }' ||
  fail "the car stood on the other game after the exit (our copy: ${rolled0} -> ${rolled1})"
# Never handed back to MoveBody at the exit: the passenger's car would stand
# a frame (vehicles.md, "The ride's frame").
reject 'ride early: engine frame [0-9]+: .*handed back to MoveBody'
pause 2 # settle: the measurement: 3 s after the exit
# The same place on both games while it rolls (the 45 m of 2026-12-23
# 17:39 fails it): a state's delay at 10 m/s is a metre or two.
car_apart 3s 10 "$pid"
shotpair pair-driver-jumps-out-guest-3s
query own mounted
expect_value "$own" '~' ' seat_front_right '
pause 6 # settle: the car at rest on both games before the end
car_apart rest 4 "$pid"
shotpair pair-driver-jumps-out-guest-rest
cmd vehicle unride
expect 'vehicle ride: out' 10
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
