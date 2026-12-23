# Shot 5 (4 s kept): gangers attack both Vs in the open, Rook firing beside Nova at the same gangers; filmed from Nova's eyes
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
source tools/showcase/shots/common.sh
allow_fallback "hit shown by twitch"
place=${PLACE:-test-field}
showcase_session
at "$place"
# Rook 2.5 m to Nova's right and a step ahead: at the edge of Nova's view
# when it aims ahead.
pat "$(offset "$place" 1.0 2.5)"
cmd test give Items.Preset_Lexington_Default
pcmd test give Items.Preset_Lexington_Default
pause 5 # settle: the first draw's equip animation
mark
cmd npc hostile
expect 'npc hostile: .* spawning \(true\)' 10
pause 2 # settle: spawned before its stats change
cmd npc hostile open
rec_start ours
pilot_bg partner tools/pilot/routines/shoot-nearest.pilot
rook=$!
pilot_bg ours tools/pilot/routines/shoot-hostile.pilot
nova=$!
wait "$nova" || true
pause 1
rec_stop
wait "$rook" || true
cmd npc hostile clear
