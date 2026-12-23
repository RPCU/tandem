# Shot 6, the last (6.5 s kept): Nova at the wheel of its parked car, Rook its passenger leaning out and shooting a ganger down, then Nova drawing too; filmed from Nova's eyes
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
source tools/showcase/shots/common.sh
# As pair-car-gunfight, its checks left to it: here the picture.
allow_fallback "hit shown by twitch"
showcase_session
cmd test give Items.Preset_Lexington_Default
pcmd test give Items.Preset_Lexington_Default
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_front_right" 10
pause 2 # settle: the seat's entry animation over before the draw
await_pvalue pworld = running 15 world
pcmd wheels draw
await_pvalue pmode = 2 10 weapons
mark
cmd npc hostile puppets in sight
expect 'npc hostile: .* spawning \(true\)' 10
pause 2 # settle: spawned before its stats change
cmd npc hostile open
expect "npc hostile: combat target player [0-9]+'s puppet" 30
# Nova's view on the ganger, Rook leaning out between when it stands on
# the passenger's side (which side it spawns on: to check on the day).
look=$(
  pilot_file look <<P
limit 30
act target hostile 40
optional act look target 10
wait 10
P
)
rec_start ours
pilot_bg ours "$look"
pilot_bg partner tools/pilot/routines/shoot-seated.pilot
rook=$!
pause 7
# Then Nova draws at the wheel and fires as well (driver combat).
cmd wheels draw
cmd npc hostile in sight
pause 2
pilot_bg ours tools/pilot/routines/shoot-seated.pilot
nova=$!
pause 8
rec_stop
kill "$rook" "$nova" 2>/dev/null || true
cmd npc hostile clear
