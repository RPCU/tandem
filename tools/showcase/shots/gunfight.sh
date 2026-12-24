# Shot 7, the last (4 s kept): Nova's car seen from outside (the game's third-person camera), Rook leaning out of the passenger window and firing at the gangers ahead; filmed from Nova's game
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
# As pair-car-gunfight, its checks left to it: here the picture.
allow_fallback "hit shown by twitch"
showcase_session
at "${PLACE:-kabuki-east-road}"
cmd test give Items.Preset_Lexington_Default
pcmd test give Items.Preset_Lexington_Default
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_front_right" 10
pause 2 # settle: the seat's entry animation over before the draw
await_pvalue pworld = running 15 world
# Nova's camera outside the car (the game's own third-person views):
# Nova at the wheel, Rook leaning out of the passenger window.
cmd vehicle camera "${SHOWCASE_CAM:-medium}"
expect 'vehicle camera: ' 5
pcmd wheels draw
await_pvalue pmode = 2 10 weapons
mark
# Two gangers ahead in sight, hostile to the puppets (Rook) and to Nova.
cmd npc hostile puppets in sight
expect 'npc hostile: .* spawning \(true\)' 10
pause 1
cmd npc hostile in sight
pause 2 # settle: spawned before their stats change
cmd npc hostile open
expect "npc hostile: combat target player [0-9]+'s puppet" 30
rec_start ours
pause 1 # lead-in: the car, the gangers ahead
pilot_bg partner tools/pilot/routines/shoot-seated.pilot
rook=$!
pause 9
rec_stop
kill "$rook" 2>/dev/null || true
cmd vehicle camera fpp
cmd npc hostile clear
