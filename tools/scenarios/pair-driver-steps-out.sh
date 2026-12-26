# Two games: our V, at the wheel of its car with the partner's V beside it, steps out for 10 s and gets back to the wheel; the partner stays in its passenger seat on both games, and the car drives on
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# gunfight2-223349 (rc-041b, 2026-12-23): the vehicle state machine slid
# the passenger into the driver's seat 1.5 s after the driver's puppet was
# out (PassangerSwitchSeatsCondition, unasked), "our seat: seat_front_left
# (car of player 1)" on the partner's game; the driver could not get back
# in ("seat taken"). TandemSeats.PassengerSlides keeps a seat a player's
# puppet drove from: the passenger stays, the wheel waits for its driver.
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
cmd god on
pcmd god on
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
# The partner beside the driver: only the front passenger's seat slides.
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_front_right" 10
await_value seated '~' ' seat_front_right ' 15 mounted player "$pid"
pause 2 # settle: the seat's entry over before the driver leaves; no line says it
mark
pmark
{
  echo 'limit 20'
  echo 'needs veh == 1'
  echo 'act exit'
  echo 'until veh == 0 timeout 12'
} >"$out/driver-out.pilot"
pilot "$out/driver-out.pilot"
out_in=1
expect_partner 'player 1: out of its seat \(the engine.s exit over\)' 10
pause 10 # out 10 s: the game's switch came 1.5 s after the exit (2026-12-23)
pquery pown mounted
expect_value "$pown" '~' ' seat_front_right '
query hseat mounted player "$pid"
expect_value "$hseat" '~' ' seat_front_right '
reject_partner 'our seat: [^ ]+ seat_front_left \(car of player 1\)'
shotpair pair-driver-steps-out-waiting
# Back to the wheel, and on.
{
  echo 'limit 60'
  echo 'needs veh == 0'
  echo 'until car > 0 and car < 20 timeout 20'
  echo 'act mount'
  echo 'until veh == 1 and seat == driver timeout 12'
  echo 'wait 1'
  # (The game's AutoDrive keeps to the road: 40 m due +Y ran into dumpsters.)
  echo 'until autoavail == 1 timeout 15'
  echo 'act autodrive on'
  echo 'until auto == 1 timeout 5'
  echo 'until speed > 5 timeout 30'
  echo 'optional act autodrive off'
  echo 'trigger lt 1 3'
  echo 'until speed < 0.5 timeout 10'
} >"$out/driver-in.pilot"
pilot "$out/driver-in.pilot"
out_in=$((out_in + 1))
happened "$out_in" 'times the driver got out or in beside a seated passenger'
await_pvalue pback '~' ' seat_front_left ' 15 mounted player 1
pquery pown mounted
expect_value "$pown" '~' ' seat_front_right '
shotpair pair-driver-steps-out-on
pcmd vehicle unride
expect_partner 'vehicle ride: out' 10
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
