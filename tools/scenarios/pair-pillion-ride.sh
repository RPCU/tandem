# Two games: a minute on the back of the partner's bike, with turns both ways, hard braking and a jump off a kerb, stills from the side, from behind and in first person; then the rider gets off first and the passenger stays
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# vehicles.md, "On the back of a bike". The stills are for the eye: hands
# on the rider's waist, knees outside its hips, nobody through the bike.
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
cmd god on
pcmd god on
# The Kusanagi unless BIKE names another kind (sportbike2_vehicle the Arch,
# sportbike3_vehicle the Apollo): its passenger sits highest.
cmd garage bike "${BIKE:-sportbike1_vehicle}"
expect 'garage: our bike [^ ]+ called' 10
take_car
await_pvalue rider '~' ' seat_front_left ' 30 mounted player 1
query here position
# (2026-12-24) the route along the bike's own heading: 60 m due +Y
# ran into the dumpsters by the wall at (-924 1852)
ahead=$(awk -v h="$here" -v d=60 'BEGIN { split(h, a, " "); r = a[4] * 3.14159265 / 180; printf "%.1f %.1f", a[1] - d * sin(r), a[2] + d * cos(r) }')
pat "$(awk '{ print $1 + 1.6, $2 - 0.4, $3, 90 }' <<<"$here")"
pcmd vehicle pillion
expect "pillion: player $pid holds the rider" 15
cmd vehicle camera close
pause 2 # settle: the camera behind the bike; no line says it
shotpair pair-pillion-ride-still
pcmd vehicle camera fpp
pause 2 # settle: first person; no line says it
shotpair pair-pillion-ride-still-fpp
expect_partner "pillion: our V's eyes settled: clear; " 5
# The passenger looks aside in first person: our game sees its head and trunk
# turn after it, its hands on the rider (vehicles.md; pillion::LookAside).
pwatch() { # NAME STICK SECONDS
  printf 'limit 10\nstick right %s 0 %s\nstick right 0 0\n' "$2" "$3" >"$out/pwatch.pilot"
  pgame pilot run "$out/pwatch.pilot" >"$out/pilot-partner-look.log" 2>&1 ||
    fail "the partner did not look aside: $(tail -2 "$out/pilot-partner-look.log" | tr '\n' ' ')"
  pause 1 # its pose is on its way
  shotpair "pair-pillion-ride-look-$1"
}
pwatch right 1 0.95
pwatch left -1 1.9
pwatch ahead 1 0.95
seats_watch both
mark
pmark
{
  echo 'limit 100'
  echo 'needs veh == 1'
  echo 'calibrate steer'
  echo "drive $ahead speed 12"
  echo 'trigger lt 1 3'
  echo 'until speed < 0.5 timeout 10'
  # The game's own AutoDrive from here (its turns, its braking): a fixed
  # route ended in a wall (2026-12-24).
  echo 'optional act autodrive on'
  echo 'wait 40'
  echo 'optional act autodrive off'
  echo 'trigger lt 1 3'
  echo 'until speed < 0.5 timeout 10'
} >"$out/pillion-ride.pilot"
$game pilot run "$out/pillion-ride.pilot" >"$out/pilot-ride.log" 2>&1 &
riding=$!
for n in 1 2 3 4 5; do
  pause 5 # the ride goes on: a still every few seconds, in the turns and the braking
  shotpair "pair-pillion-ride-$n"
done
wait "$riding" || fail "the rider's routine did not pass: $(tail -2 "$out/pilot-ride.log" | tr '\n' ' ')"
seats_kept both
expect 'ride watch: a seated puppet, [1-9][0-9]* frames at speed .*its origin off its seat by 0(\.0[0-9]*)? m at most \(seat read true\)' 5
expect_partner 'ride watch: a seated puppet, [1-9][0-9]* frames at speed .*its origin off its seat by 0(\.0[0-9]*)? m at most \(seat read true\)' 5
reject "pillion: player $pid lets go"
await_pvalue pown '~' ' seat_back_left ' 5 mounted
# The rider gets off: the passenger stays behind, its hands on its thighs.
{
  echo 'limit 20'
  echo 'needs veh == 1'
  echo 'act exit'
  echo 'until veh == 0 timeout 12'
} >"$out/rider-off.pilot"
pilot "$out/rider-off.pilot"
expect "pillion: player $pid rests its hands" 10
pause 3 # the game's own switch to a free driver's seat comes 0.2 s to 1.5 s after
await_pvalue pown '~' ' seat_back_left ' 5 mounted
shotpair pair-pillion-ride-alone
pcmd vehicle camera fpp
cmd vehicle camera fpp
pgame pilot run tools/pilot/routines/leave-car.pilot >"$out/pilot-partner-off.log" 2>&1 ||
  fail "the partner did not get off: $(tail -2 "$out/pilot-partner-off.log" | tr '\n' ' ')"
expect "player $pid: out of its seat" 15
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
