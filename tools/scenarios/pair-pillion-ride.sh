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
pat "$(awk '{ print $1 + 1.6, $2 - 0.4, $3, 90 }' <<<"$here")"
pcmd vehicle pillion
expect "pillion: player $pid holds the rider" 15
pcmd vehicle camera close
cmd vehicle camera close
pause 2 # settle: the camera behind the bike; no line says it
# turn_view SECONDS: the partner's camera round the bike, by its right stick.
turn_view() {
  printf 'limit 10\nstick right 1 0 %s\nstick right 0 0\n' "$1" >"$out/turn-view.pilot"
  pgame pilot run "$out/turn-view.pilot" >"$out/pilot-turn-view.log" 2>&1 ||
    note "the partner's view did not turn: $(tail -1 "$out/pilot-turn-view.log")"
}
# At a stand from behind, then round the bike.
shotpair pair-pillion-ride-still
for n in 1 2 3; do
  turn_view 0.7
  shotpair "pair-pillion-ride-round-$n"
done
pcmd vehicle camera fpp
pause 2 # settle: first person; no line says it
shotpair pair-pillion-ride-still-fpp
expect_partner "pillion: our V's eyes before they move: " 5
expect_partner "pillion: our V's eyes moved: " 5
pcmd vehicle camera close
cmd vehicle ride watch
pcmd vehicle ride watch
mark
pmark
{
  echo 'limit 100'
  echo 'needs veh == 1'
  echo 'calibrate steer'
  echo 'drive ~0 ~60 speed 12'
  echo 'drive ~40 ~90 speed 12'
  echo 'drive ~40 ~150 speed 16'
  echo 'trigger lt 1 3'
  echo 'until speed < 0.5 timeout 10'
  echo 'drive ~-30 ~60 speed 12'
  echo 'drive ~0 ~120 speed 16'
  echo 'trigger lt 1 3'
  echo 'until speed < 0.5 timeout 10'
} >"$out/pillion-ride.pilot"
$game pilot run "$out/pillion-ride.pilot" >"$out/pilot-ride.log" 2>&1 &
riding=$!
for n in 1 2 3 4 5; do
  pause 5                         # the ride goes on: a still every few seconds, in the turns and the braking
  [ "$n" -lt 3 ] || turn_view 0.7 # the last ones from the side
  shotpair "pair-pillion-ride-$n"
done
wait "$riding" || fail "the rider's routine did not pass: $(tail -2 "$out/pilot-ride.log" | tr '\n' ' ')"
cmd vehicle ride watch
pcmd vehicle ride watch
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
