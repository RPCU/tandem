# Two games: the partner's V (the guest's) drives our car (the host's, lent to it) at 15 m/s with our V beside it and jumps out; our car rolls on on both games (it stood still on ours from that frame until 2026-12-24)
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# a142's take of 2026-12-23 17:39 (frame 18159): the host riding in its own
# car a guest drove, the guest out by an unmount at 15.6 m/s; the car stood
# still on the host's game ("car left parked") while it rolled on 45 m on
# the guest's. A lent car rolls on as the driver's game's since 2026-12-24
# (vehicle-combat.md, "The car rolls on, still ours"). The driver jumps out
# by its exit button (the game's SpeedExitingEvents). Both games record the
# ride (`vehicle ride record`); pictures at 1 s, 3 s and at rest.
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
cmd god on
pcmd god on
# Our car, then our V to its front passenger's seat and the partner at its
# wheel (lend: crew, tandem.ini's default).
take_car
{
  echo 'limit 30'
  echo 'needs veh == 1'
  echo 'act exit'
  echo 'until veh == 0 timeout 12'
  echo 'act mount seat_front_right'
  echo 'until veh == 1 timeout 12'
} >"$out/host-aside.pilot"
pilot "$out/host-aside.pilot"
query car summons ours
pat "$(awk -v c="$car" 'BEGIN { split(c, p, " "); printf "%.2f %.2f %.2f 0", p[1] - 3, p[2], p[3] + 0.3 }')"
{
  echo 'limit 30'
  echo 'needs veh == 0'
  echo 'act mount'
  echo 'until veh == 1 and seat == driver timeout 12'
} >"$out/partner-wheel.pilot"
pgame pilot run "$out/partner-wheel.pilot" >"$out/pilot-partner-wheel.log" 2>&1 ||
  fail "the partner did not take our car's wheel ($out/pilot-partner-wheel.log)"
await_value hdriver '~' ' seat_front_left ' 30 mounted player "$pid"
reject 'garage: .*refused'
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
pgame pilot run "$out/driver-jumps.pilot" >"$out/pilot-partner-jumps.log" 2>&1 ||
  fail "the partner's pilot did not pass ($out/pilot-partner-jumps.log)"
expect_partner 'wheels: our V left vehicle [0-9]+ the hard way \(kind [0-9]+, [0-9.]+ m/s, it rolls on\)' 5
expect 'wheels: player [0-9]+.s car rolls on with nobody at the wheel' 5
pause 1 # settle: the measurement: the car 1 s after the exit on both screens
shotpair pair-driver-jumps-out-lent-1s
pause 2 # settle: the measurement: 3 s after the exit
shotpair pair-driver-jumps-out-lent-3s
query own mounted
expect_value "$own" '~' ' seat_front_right '
pause 6 # settle: the car at rest on both games before the end
shotpair pair-driver-jumps-out-lent-rest
{
  echo 'limit 20'
  echo 'needs veh == 1'
  echo 'act exit'
  echo 'until veh == 0 timeout 12'
} >"$out/host-out.pilot"
pilot "$out/host-out.pilot"
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
