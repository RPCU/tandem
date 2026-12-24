# Shot 16, the fight retaken (8 to 12 s kept): three gangers in the open by day, Nova and Rook firing side by side, each ganger falling to their shots alone (no command decides who falls); filmed from Nova's eyes
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
# The fight shot (fight.sh) ended with "npc defeat by 5/1": the
# defeats given by command, a staged result. Here every ganger falls
# to the players' fire or stands: guns that bring one down in a few hits
# (Nova: Overture, Rook: Carnage at under 10 m), the pilots firing until
# none stands. The gangers' spawn is the set up (said in shots.txt).
allow_fallback "hit shown by twitch"
place=${PLACE:-kabuki-east-road}
showcase_session
at "$place"
# Rook ahead and to Nova's right, in the front third of Nova's view while
# Nova aims at the gangers 12 m ahead.
pat "$(offset "$place" 3.0 1.8)"
cmd test give "${NOVA_GUN:-Items.Preset_Overture_Kerry}"
pcmd test give "${ROOK_GUN:-Items.Preset_Carnage_Default}"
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
limit 40
act target hostile 40 $gun
check tid != 0
act equip weapon
until weapon == 1 timeout 6
repeat 30
  optional act target hostile 40 $gun
  if tdead == 0
    optional act look target 1
    optional face target tolerance 4 timeout 2
    trigger rt 1 0.25
  end
  wait 0.4
end
P
)
rook_fire=$(
  pilot_file rook-fire <<P
limit 40
act target proxy
check tid != 0
act equip weapon
until weapon == 1 timeout 6
# Carnage reaches 10 m: Rook steps in, as a player with a shotgun does.
optional walk target within 8 pace walk timeout 5
repeat 30
  optional act target proxy
  if tdead == 0
    optional act look target 1
    optional face target tolerance 4 timeout 2
    trigger rt 1 0.25
  end
  wait 0.5
end
P
)
rec_start ours partner # (the sixth cut: both views of the same moment, synced by their sound)
pause 1                # lead-in: both Vs standing, the gangers ahead
pilot_bg partner "$rook_fire"
rook=$!
pilot_bg ours "$nova_fire"
nova=$!
# Every ganger down to the players' shots, or the take ends at the
# pilots' limit: no command ends the fight.
wait "$nova" || true
wait "$rook" || true
pause 2
rec_stop
# (A ganger still standing at the end: the take is cut before the end,
# or retaken; never finished by command.)
cmd npc hostile clear
