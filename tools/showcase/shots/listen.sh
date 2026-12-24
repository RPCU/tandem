# Shot 4 (3 s kept): Nova talks to Viktor at his clinic, Rook stands aside and hears it, the game's subtitles on its screen; filmed from Rook's eyes
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
# As pair-listen-host: Viktor's default dialogue played by the host's game
# (story scene play, scene_test), the partner near.
scene='base\quest\tertiary_characters\default_dialogues\victor_vector_default.scene'
allow_fallback "listen hub"
allow_fallback "v lipsync"
allow_fallback "workspot not entered"
SHOWCASE_SKIP=0 # indoors: the hour does not show
showcase_session
at vik-garage
# Rook 2.2 m behind Nova's stool spot and 1.4 m to its side, facing Viktor
# past Nova: Nova's profile and Viktor both in Rook's view.
stand=$(offset vik-stool -2.2 1.4)
pat "$(echo "$stand" | awk -v y="$(yaw_to "$stand" "$(offset vik-stool 1.5 0)")" '{ print $1, $2, $3, y }')"
scene_info "$scene"
cmd story scene play cast on
at vik-stool
pause 2 # settle: Nova's arrival on the stool off Rook's picture
rec_start partner
pause 1 # lead-in: Viktor's greeting (3.4 s before the hub) kept whole
mark
cmd story scene play "$scene" victor_vector_default_start
expect 'scene play: (playing|refused)' 15
since | has -E 'scene play: playing' || fail "the scene did not start"
pause 8 # Viktor's greeting, then the hub (the cut ends before it)
rec_stop
cmd story scene play stop
