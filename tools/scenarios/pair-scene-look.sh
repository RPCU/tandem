# Two games, a real scene: our game (the host) plays a vanilla scene by the scene system's own entry (story scene play, §13.180) while the partner watches our V from its own, 3 m off; screenshot pairs every few seconds, both games' scene, voice and subtitle lines kept
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# A look, not a verdict on the picture: the pairs (pair-scene-look-N.png
# and -partner.png) are for a person to read. SCENE (a .scene path) and
# ENTRY (its entry point, from `story scene play info`) pick the scene;
# SHOTS (8) how many pairs, PERIOD (3 s) how far apart.
scene=${SCENE:-base\\quest\\minor_quests\\mq000\\scenes\\mq000_01_apartment.scene}
entry=${ENTRY:-}
shots=${SHOTS:-8}
period=${PERIOD:-3}
ensure host scene_test=on
partner_join
# The partner 3 m off, facing our V's puppet.
pat "$(spot test-field | awk '{ print $1 + 3, $2, $3, $4 }')"
pcmd prompts face
pause 2
mark
pmark
cmd story scene play info "$scene"
pause 3
cmd story scene play info "$scene"
pause 2
note "$(since | grep -E 'scene play: ' | tail -8 | sed 's/.*scene play: //' | tr '\n' '|')"
cmd story scene play cast on
# shellcheck disable=SC2086 # (no entry: none passed)
cmd story scene play "$scene" $entry
expect 'scene play: (playing|refused)' 15
since | grep -qE 'scene play: playing' || fail "the scene did not start: $(since | grep -E 'scene play: refused' | tail -1 | sed 's/.*scene play: //')"
for i in $(seq 1 "$shots"); do
  pause "$period"
  shotpair "pair-scene-look-$i"
done
cmd story scene play state
pause 2
note "$(since | grep -E 'scene play: |scene: ' | tail -12 | sed 's/.*\] //' | tr '\n' '|')"
note "partner: $(psince | grep -E 'scene: |subtitle|voice|watch camera|camera' | tail -12 | sed 's/.*\] //' | tr '\n' '|')"
cmd story scene play stop
cmd story scene play cast off
pause 3
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
