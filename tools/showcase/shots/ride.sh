# Shot 2 (4.5 s kept): Nova drives its car along Kabuki's east road, Rook rides beside it; filmed from Rook's eyes, turned towards Nova at the wheel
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
# briefly; tune its strength on the day: about 60 degrees).
turn=$(
  pilot_file turn <<P
limit 20
stick right ${SHOWCASE_TURN:--0.55} 0 0.5
wait 12
P
)
# Nova drives ahead along the road, 40, 90, 150 m (forward of the fixture's
# yaw: check on the day that it is the road's way), at city pace.
read -r ax ay _ <<<"$(offset "$place" 40 0)"
read -r bx by _ <<<"$(offset "$place" 90 0)"
read -r cx cy _ <<<"$(offset "$place" 150 0)"
drive=$(
  pilot_file drive <<P
limit 90
needs veh == 1
calibrate steer
drive $ax $ay speed 9
drive $bx $by speed 12
drive $cx $cy speed 12
P
)
pilot_bg partner "$turn"
turner=$!
pause 1
rec_start partner
pilot_bg ours "$drive"
driver=$!
wait "$driver" || note "the drive: $(grep -E 'FAIL|WARN' "$out/pilot-drive.log" | tail -1)"
pause 1
rec_stop
wait "$turner" || true
