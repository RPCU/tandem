# Shot 2 (4 s kept): Nova's car drives itself along Kabuki's east road by day, Rook in the passenger seat; filmed from Nova's game, its camera outside the car
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
place=${PLACE:-kabuki-east-road}
showcase_session
at "$place"
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_front_right" 10
pause 3 # settle: the seat's entry animation over
# Nova's camera outside its car (the game's third-person view), turned
# a little to the passenger's side once under way (the drive's own
# pilot: one pilot a game) so Rook's seat shows.
cmd vehicle camera "${SHOWCASE_CAM:-medium}"
expect 'vehicle camera: ' 5
# Nova's car drives itself along the road (patch 2.3's AutoDrive, the
# pilot's act autodrive): on an instance the pilot plays keys, and the
# pad's drive needs a trigger's travel (take 1: "the right trigger did not
# move the car").
drive=$(
  pilot_file drive <<P
limit 60
needs veh == 1
act autodrive on
until auto == 1 timeout 5
wait 2
stick right ${SHOWCASE_ORBIT:-0.5} 0 0.4
wait 10
optional act autodrive off
P
)
rec_start ours
pilot_bg ours "$drive"
driver=$!
status=0
wait "$driver" || status=$?
pause 1
rec_stop
# A car that never drove is no take (take 5: AutoDrive "not available
# here", the car summoned onto the walkway above the road).
[ "$status" = 0 ] || fail "the drive: $(grep -E 'FAIL|WARN' "$out/pilot-drive.log" | tail -1)"
cmd vehicle camera fpp
