# Shot 5 (4 s kept): three gangers in the open by day, Rook firing beside Nova at them, one going down to each; filmed from Nova's eyes
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
allow_fallback "hit shown by twitch"
place=${PLACE:-kabuki-east-road}
showcase_session
at "$place"
# Rook ahead and to Nova's right, in the front third of Nova's view while
# Nova aims at the gangers 12 m ahead.
pat "$(offset "$place" 3.0 1.8)"
cmd test give Items.Preset_Lexington_Default
pcmd test give Items.Preset_Lexington_Default
pause 5 # settle: the first draw's equip animation
# Three gangers 12 m off, 25 degrees apart: Nova turned for each spawn
# ("npc hostile" spawns straight ahead of our V), then faced back.
yaw=$(spot "$place" | awk '{ print $4 }')
for turn in -25 0 25; do
  mark
  at "$(offset "$place" 0 0 "$(awk -v y="$yaw" -v t="$turn" 'BEGIN { print y + t }')")"
  pause 1
  cmd npc hostile
  expect 'npc hostile: .* spawning \(true\)' 10
done
at "$place"
pause 2 # settle: spawned before their stats change
cmd npc hostile open
# The gangers by their record: "act target hostile" found none on take 1
# (its attitude to our V reads 1 until it is hostile again).
gun=Character.kab_tyger_claws_biker1_ranged1_saratoga_ma
nova_fire=$(
  pilot_file nova-fire <<P
limit 60
act target hostile 40 $gun
check tid != 0
act equip weapon
until weapon == 1 timeout 6
repeat 16
  optional act target hostile 40 $gun
  optional act look target 1
  optional face target tolerance 4 timeout 2
  trigger rt 1 0.25
  wait 0.4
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
repeat 16
  optional act target proxy
  optional act look target 1
  optional face target tolerance 4 timeout 2
  trigger rt 1 0.25
  wait 0.5
end
P
)
rec_start ours
pause 1 # lead-in: both Vs standing, the gangers ahead
pilot_bg partner "$rook_fire"
rook=$!
pilot_bg ours "$nova_fire"
nova=$!
# One ganger down to each player (the game's defeat, its credit to that
# player: their Lexington hits alone take some 30 to bring one down).
pause 4
cmd npc defeat by 5
pause 2
cmd npc defeat by 1
wait "$nova" || true
pause 2
rec_stop
wait "$rook" || true
cmd npc hostile clear
