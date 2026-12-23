# Shot 5 (3.5 s kept): gangers attack both Vs in the open, Rook firing beside Nova at the same gangers; filmed from Nova's eyes
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
source tools/showcase/shots/common.sh
allow_fallback "hit shown by twitch"
place=${PLACE:-test-field}
showcase_session
at "$place"
# Rook a few steps ahead and to Nova's right, inside Nova's view (about
# 25 degrees off its centre) while Nova aims at the ganger 12 m ahead.
pat "$(offset "$place" 3.5 1.6)"
cmd test give Items.Preset_Lexington_Default
pcmd test give Items.Preset_Lexington_Default
pause 5 # settle: the first draw's equip animation
mark
cmd npc hostile
expect 'npc hostile: .* spawning \(true\)' 10
pause 2 # settle: spawned before its stats change
cmd npc hostile open
# The ganger by its record: "act target hostile" found none on take 1
# (its attitude to our V reads 1 until it is hostile again), and
# shoot-hostile ended before its first shot.
gun=Character.kab_tyger_claws_biker1_ranged1_saratoga_ma
nova_fire=$(
  pilot_file nova-fire <<P
limit 60
act target hostile 40 $gun
check tid != 0
act equip weapon
until weapon == 1 timeout 6
repeat 20
  if tdead == 0
    optional act look target 1
    optional face target tolerance 4 timeout 2
    trigger rt 1 0.25
    wait 0.5
  end
end
P
)
rook_fire=$(
  pilot_file rook-fire <<P
limit 60
act target proxy
check tid != 0
act equip weapon
until weapon == 1 timeout 6
repeat 12
  optional act look target 1
  optional face target tolerance 4 timeout 2
  trigger rt 1 0.25
  wait 0.7
end
P
)
rec_start ours
pause 1 # lead-in: both Vs standing, the ganger ahead
pilot_bg partner "$rook_fire"
rook=$!
pilot_bg ours "$nova_fire"
nova=$!
wait "$nova" || true
pause 2
rec_stop
wait "$rook" || true
cmd npc hostile clear
