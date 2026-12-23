# Shot 2 (4 s kept): Nova's car drives itself along Kabuki's east road, Rook rides beside it; filmed from Rook's eyes, turned towards Nova at the wheel
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
source tools/showcase/shots/common.sh
place=${PLACE:-kabuki-east-road}
showcase_session
at "$place"
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_front_right" 10
pause 3 # settle: the seat's entry animation over
# Rook's head turned left, to the driver (the pad's right stick, held
# briefly: about 60 degrees; take 1's -0.55 for 0.5 s turned it about 25).
turn=$(
  pilot_file turn <<P
limit 30
needs veh == 1
wait 2
stick right ${SHOWCASE_TURN:--0.9} 0 0.75
wait 14
P
)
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
wait 12
optional act autodrive off
P
)
pilot_bg partner "$turn"
turner=$!
pause 4 # the turn done (take 2's tripped on a stalled state at 1.6 s: it never turned)
rec_start partner
pilot_bg ours "$drive"
driver=$!
wait "$driver" || note "the drive: $(grep -E 'FAIL|WARN' "$out/pilot-drive.log" | tail -1)"
pause 1
rec_stop
wait "$turner" || true
