# Two games: our V on its bike at a stand, the partner's V gets on behind it into the seat the session gave the bike, both bodies stay on their seats on both games over a short straight ride, and it gets off
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# vehicles.md, "On the back of a bike". The first proof: the engine takes
# the added seat (its slot, its data), V's own state machine sits in it.
# `vehicle pillion` asks for the mount the game's prompt asks for; the
# prompt itself is for a hand on the partner's game (or the film).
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
mark
pmark
pcmd vehicle pillion
expect_partner "vehicle pillion: player 1's [^ ]+: offer 1, back seat read true " 5
expect_partner 'our seat: [^ ]+ seat_back_left \(car of player 1\)' 10
expect "player $pid: gets into seat_back_left the engine.s way" 10
pause 1 # settle: the shots catch the body getting on
shotpair pair-pillion-seat-on
expect "player $pid: in its seat seat_back_left" 10
expect "pillion: player $pid holds the rider" 5
await_value behind '~' ' seat_back_left ' 15 mounted player "$pid"
reject 'degraded: fallback seat move'
pcmd vehicle camera medium
shotpair pair-pillion-seat-still
# A short straight ride: both puppets' origins on their seats, frame by frame.
cmd vehicle ride watch
pcmd vehicle ride watch
{
  echo 'limit 40'
  echo 'needs veh == 1'
  echo 'calibrate steer'
  echo 'drive ~0 ~40 speed 8'
  echo 'trigger lt 1 3'
  echo 'until speed < 0.5 timeout 10'
} >"$out/pillion-straight.pilot"
pilot "$out/pillion-straight.pilot"
cmd vehicle ride watch
pcmd vehicle ride watch
expect 'ride watch: a seated puppet, [1-9][0-9]* frames at speed .*its origin off its seat by 0(\.0[0-9]*)? m at most \(seat read true\)' 5
expect_partner 'ride watch: a seated puppet, [1-9][0-9]* frames at speed .*its origin off its seat by 0(\.0[0-9]*)? m at most \(seat read true\)' 5
await_pvalue pown '~' ' seat_back_left ' 5 mounted
shotpair pair-pillion-seat-stopped
pgame pilot run tools/pilot/routines/leave-car.pilot >"$out/pilot-partner-off.log" 2>&1 ||
  fail "the partner did not get off: $(tail -2 "$out/pilot-partner-off.log" | tr '\n' ' ')"
expect "player $pid: gets out of seat_back_left the engine.s way" 10
expect "pillion: player $pid lets go" 5
expect "player $pid: out of its seat \(the engine.s exit over\)" 10
query pback mounted player "$pid"
expect_value "$pback" = none
await_pvalue rider '~' ' seat_front_left ' 5 mounted player 1
pcmd vehicle camera fpp
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
