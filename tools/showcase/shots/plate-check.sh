# local check (not for the branch): the partner's nameplate on Nova's screen with Rook seated and the camera outside
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
allow_fallback "hit shown by twitch"
showcase_session
at "${PLACE:-kabuki-east-road}"
cmd test give Items.Preset_Lexington_Default
pcmd test give Items.Preset_Lexington_Default
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_front_right" 10
pause 3
query plist players
note "players: $plist"
rid=$(grep -oE '^[0-9]+' <<<"$plist" | head -1)
query plate_fpp nameplate player "$rid"
note "plate, camera fpp: $plate_fpp"
cmd vehicle camera medium
expect 'vehicle camera: ' 5
pause 3
query plate_med nameplate player "$rid"
note "plate, camera medium: $plate_med"
query plate_path nameplate path player "$rid"
note "plate path: $plate_path"
shot plate-check-medium
cmd vehicle camera fpp
