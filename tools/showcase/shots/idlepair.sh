# local measure (not for the branch): two games in a session at kabuki-east-road, Nova in its car, Rook beside: anya's load with the partner recorded 20 s, then without
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
SHOWCASE_SKIP=0 showcase_session
at "${PLACE:-kabuki-east-road}"
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_front_right" 10
pause 5
rec_start partner
note "load: with capture $(date +%T.%3N)"
"$S_LOAD" "${LOAD_TAG:-light} setup, with capture (two games 720p30, in the car standing, partner recorded)"
rec_stop
pause 3
note "load: without capture $(date +%T.%3N)"
"$S_LOAD" "${LOAD_TAG:-light} setup, without capture (two games 720p30, in the car standing)"
