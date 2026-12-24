# Shot todo-pillion (the sixth cut, 4 s kept): Rook rides on the back of Nova's bike down a clean street and looks left and right at it; recorded on both games: Nova's in the game's camera behind the bike (both Vs, Rook's head turning), then in first person, Rook's in first person
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# As pair-pillion-ride and pillion-look (round-5): the bike called from the
# garage and Rook's seat taken by "vehicle pillion" are the set up; the ride
# is the rider's pilot and the game's own AutoDrive, the looks Rook's right
# stick (its own camera; our game turns its puppet's head and trunk after
# it, pillion::LookAside). The game has no side camera on a bike: the
# outside view is its camera behind the bike ("vehicle camera close").
# Spoils it: a hand off the rider's waist, a knee through the bike, a
# co-op notice, the bike into traffic or a wall (another PLACE then).
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
allow_fallback "workspot not entered"
# A clean street by day (SHOWCASE_HOUR=22 for the neon night), in the sun.
export SHOWCASE_HOUR=${SHOWCASE_HOUR:-13}
export SHOWCASE_WEATHER=${SHOWCASE_WEATHER:-24h_weather_sunny}
showcase_session
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
# showcase_session's offer moves the log mark past the join: the partner's accept names it
[ -n "$pid" ] || pid=$(since | grep -oE 'player [0-9]+ accepted our offer' | tail -1 | grep -oE '[0-9]+' | head -1)
place=${PLACE:-kabuki-east-road}
at "${place//_/ }"
# The Kusanagi unless BIKE names another kind (its passenger sits highest).
cmd garage bike "${BIKE:-sportbike1_vehicle}"
expect 'garage: our bike [^ ]+ called' 10
take_car
await_pvalue rider '~' ' seat_front_left ' 30 mounted player 1
query here position
pat "$(awk '{ print $1 + 1.6, $2 - 0.4, $3, 90 }' <<<"$here")"
await_pvalue pworld = running 20 world
pause 2
pcmd vehicle pillion
expect "pillion: player $pid holds the rider" 15
expect_partner "pillion: our V's eyes settled: clear; " 10
cmd vehicle camera close
pcmd vehicle camera fpp
pause 2 # settle: the camera behind the bike on ours; no line says it
cmd vehicle ride watch
pcmd vehicle ride watch
# The ride: up the street, then the game's AutoDrive (its turns, its
# braking: a fixed route ended in a wall, pair-pillion-ride).
ride=$(
  pilot_file pillion-ride <<P
limit 60
needs veh == 1
calibrate steer
drive ~0 ~60 speed ${PILLION_SPEED:-10}
optional act autodrive on
wait ${PILLION_AUTODRIVE:-22}
optional act autodrive off
trigger lt 1 3
until speed < 0.5 timeout 10
P
)
# Rook looks around as a passenger does, never at one speed: eased to the
# right with a little overshoot, a pause, across to the left at another
# pace and a bit up, ahead again; then the other way round, unevenly.
look=$(
  pilot_file rook-look <<P
limit 40
wait 2.6
$(ease right 0.5 0.04 1.5)
wait 1.3
$(ease right -0.45 -0.03 2.6)
wait 0.9
$(ease right 0.25 0.06 1.1)
wait 2.4
$(ease right -0.38 0 1.2)
wait 1.7
$(ease right 0.55 -0.05 2.4)
wait 1.1
$(ease right -0.3 0.02 1.3)
P
)
rec_start ours partner
pause 1 # lead-in: the bike standing, both on it
pilot_bg ours "$ride"
riding=$!
pilot_bg partner "$look"
looking=$!
# Nova's camera behind the bike for the first looks, then its own eyes.
pause 14
cmd vehicle camera fpp
wait "$looking" || note "rook's looks: $(tail -2 "$out/pilot-partner-rook-look.log" | tr '\n' ' ')"
wait "$riding" || note "the ride: $(grep -E 'FAIL|WARN' "$out/pilot-pillion-ride.log" | tail -1)"
pause 1
rec_stop
cmd vehicle ride watch
pcmd vehicle ride watch
expect 'ride watch: a seated puppet, [1-9][0-9]* frames at speed .*its origin off its seat by 0(\.0[0-9]*)? m at most \(seat read true\)' 5
expect_partner 'ride watch: a seated puppet, [1-9][0-9]* frames at speed .*its origin off its seat by 0(\.0[0-9]*)? m at most \(seat read true\)' 5
reject "pillion: player $pid lets go"
pgame pilot run tools/pilot/routines/leave-car.pilot >"$out/pilot-partner-off.log" 2>&1 ||
  note "the partner did not get off: $(tail -2 "$out/pilot-partner-off.log" | tr '\n' ' ')"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
