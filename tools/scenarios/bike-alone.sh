# No session: a bike, built with our seat behind its rider, is the game's own to our V: it gets on, rides, brakes, is knocked off by the game's own crash, gets on again and off; no search of the game's finds our seat and our prompt says nothing
# shellcheck shell=bash disable=SC2317,SC2154
# vehicles.md, "On the back of a bike"; the readers of a vehicle's seats:
# research vehicles.md §13.469. The bike is spawned beside our V
# (`vehicle pillion solo RECORD`, PillionTest.reds): the garage's commands
# need a session.
ensure off
cmd god on
cmd vehicle pillion solo Vehicle.v_sportbike2_arch_player
expect 'vehicle pillion solo: Vehicle.v_sportbike2_arch_player spawning \(true\)' 5
pause 4 # settle: the bike built and on its wheels; no line says it
untouched="built with our seat true, its record's seats 1, .* ours found free by the game false, someone in it false, our prompt's answer 0"
cmd vehicle pillion solo beside
expect "vehicle pillion solo beside: our V in None; $untouched" 5
cmd vehicle pillion solo on
await_value rider '~' ' seat_front_left ' 15 mounted
cmd vehicle pillion solo riding
expect "vehicle pillion solo riding: our V in seat_front_left; $untouched" 5
shot bike-alone-on
{
  echo 'limit 40'
  echo 'needs veh == 1'
  echo 'calibrate steer'
  echo 'drive ~0 ~40 speed 8'
  echo 'trigger lt 1 3'
  echo 'until speed < 0.5 timeout 10'
} >"$out/bike-alone.pilot"
pilot "$out/bike-alone.pilot"
await_value rider '~' ' seat_front_left ' 5 mounted
cmd vehicle pillion solo knock
await_value fallen = none 10 mounted
shot bike-alone-knocked
pause 8 # settle: the knockdown over, our V on its feet
shot bike-alone-after
cmd vehicle pillion solo Vehicle.v_sportbike1_yaiba_kusanagi_player
pause 4 # settle: another bike, the first one lies where it fell
cmd vehicle pillion solo on
await_value rider '~' ' seat_front_left ' 15 mounted
pilot tools/pilot/routines/leave-car.pilot
await_value afoot = none 12 mounted
cmd vehicle pillion solo gone
cmd god off
reject 'pillion: '
reject 'watchdog: game thread silent'
