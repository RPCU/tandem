# A bike without a session, in one, and without one again: the game's own before and after, to ride, to crash, to every search for a seat and in a save; in the session it has our seat behind its rider, the bike that was there before the session too, and no street bike has
# shellcheck shell=bash disable=SC2317,SC2154
# vehicles.md, "On the back of a bike" (the save after a session:
# pair-pillion-save); the readers of a vehicle's seats:
# research vehicles.md §13.469. The bike is spawned beside our V
# (`vehicle pillion solo RECORD`, PillionTest.reds): the garage's commands
# need a session.
ensure off
cmd god on
cmd vehicle pillion solo Vehicle.v_sportbike2_arch_player
expect 'vehicle pillion solo: Vehicle.v_sportbike2_arch_player spawning \(true\)' 5
pause 4 # settle: the bike built and on its wheels; no line says it
untouched="our seat false, its record's seats 1, .* ours found free by the game false, someone in it false, our prompt's answer 0"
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
reject 'pillion: '
# In a session: this same bike, here before it began, has the seat once our
# V rides it; nobody else's bike has.
mark
cmd coop host
expect 'session: starting as host on UDP 27450' 10
pause 3 # settle: the session's ticks, its street running
cmd vehicle pillion solo beside
expect "vehicle pillion solo beside: our V in None; $untouched" 5
reject 'has a seat behind its rider'
cmd vehicle pillion solo on
await_value rider '~' ' seat_front_left ' 15 mounted
expect 'pillion: Vehicle.v_sportbike1_yaiba_kusanagi_player has a seat behind its rider' 5
cmd vehicle pillion solo riding
expect "vehicle pillion solo riding: our V in seat_front_left; our seat true, its record's seats 1, .* ours found free by the game false, someone in it false, our prompt's answer 0" 5
# Streamed out with the seat on it, and in again: a new body, given the seat
# once our V rides it.
pilot tools/pilot/routines/leave-car.pilot
await_value offit = none 12 mounted
cmd vehicle pillion solo gone
cmd vehicle pillion solo streams Vehicle.v_sportbike1_yaiba_kusanagi_player
pause 4 # settle: the bike built and on its wheels; no line says it
cmd vehicle pillion solo on
await_value rider '~' ' seat_front_left ' 15 mounted
expect_value "$(since | grep -c 'has a seat behind its rider')" = 2
pilot tools/pilot/routines/leave-car.pilot
await_value offit = none 12 mounted
cmd where
expect 'where: [-0-9.]+ ' 5
read -r x y z < <(since | grep -oE 'where: [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $2, $3, $4 }')
far=$(awk -v x="$x" 'BEGIN { print x + 1000 }')
cmd teleport "$far $y $z"
pause 15 # the place left behind streams out; no line says it
cmd vehicle pillion solo beside
expect 'vehicle pillion solo: no bike of the test here' 5
cmd teleport "$x $y $z"
pause 15 # and in again
cmd vehicle pillion solo beside
expect 'vehicle pillion solo beside: our V in None; our seat false' 5
cmd vehicle pillion solo on
await_value rider '~' ' seat_front_left ' 15 mounted
expect_value "$(since | grep -c 'has a seat behind its rider')" = 3
# Left while our V rides it: the game's own again under it.
cmd coop leave
expect 'pillion: Vehicle.v_sportbike1_yaiba_kusanagi_player is the game.s own again' 10
expect 'coop: left the session' 10
expect_value "$(since | grep -c 'has a seat behind its rider')" = 3
cmd vehicle pillion solo riding
expect "vehicle pillion solo riding: our V in seat_front_left; $untouched" 5
mark
pilot "$out/bike-alone.pilot"
await_value rider '~' ' seat_front_left ' 5 mounted
pilot tools/pilot/routines/leave-car.pilot
await_value afoot = none 12 mounted
shot bike-alone-after-session
cmd vehicle pillion solo gone
cmd god off
reject 'pillion: '
reject 'watchdog: game thread silent'
