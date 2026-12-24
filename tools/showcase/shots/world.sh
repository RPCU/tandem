# Shot 3 (4 s kept, split screen): both games at a crossing in the host's rain, each V looking at the other; both screens recorded at once
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
place=${PLACE:-kabuki-east-road}
showcase_session
mark
pmark
cmd weather mod "${WEATHER:-24h_weather_rain}"
expect 'weather mod: .* set as a mod would \(true\)' 5
pause 15 # settle: the partner blends to our weather over 10 s (pair-world)
here=$(offset "$place" 0 0)
there=$(offset "$place" 6 2)
at "$(echo "$here" | awk -v y="$(yaw_to "$here" "$there")" '{ print $1, $2, $3, y }')"
pat "$(echo "$there" | awk -v y="$(yaw_to "$there" "$here")" '{ print $1, $2, $3, y }')"
pause 4 # settle: both landed and the rain on both
rec_start ours partner
pause 2
# Rook steps 2 m to its left and back to face Nova again: movement on
# both screens at once.
pwalk "$(offset "$place" 6 0 "$(yaw_to "$there" "$here")")" walk
pause 4
rec_stop
