# Two games, a real scene: our game (the host) plays a vanilla scene by the scene system's own entry (story scene play, §13.180) while the partner watches our V from its own, 3 m off; screenshot pairs every few seconds, both games' scene, voice and subtitle lines kept
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instances a and c)
# needs two games
# A look, not a verdict on the picture: the pairs (pair-scene-look-N.png
# and -partner.png) are for a person to read. SCENE (a .scene path) and
# ENTRY (its entry point, from `story scene play info`) pick the scene;
# SHOTS (8) how many pairs, PERIOD (3 s) how far apart; CHOOSE (see
# below).
scene=${SCENE:-base\\quest\\minor_quests\\mq000\\scenes\\mq000_01_apartment.scene}
entry=${ENTRY:-}
shots=${SHOTS:-8}
period=${PERIOD:-3}
ensure host scene_test=on
partner_join
# The partner 3 m off, facing our V's puppet.
pat "$(spot test-field | awk '{ print $1 + 3, $2, $3, $4 }')"
pcmd prompts face
pause 2 # settle: the partner turned to our V's puppet before the marks (prompts face says nothing when it turns)
# INFO (paths split by ;): only what each scene holds, nothing played.
if [ -n "${INFO:-}" ]; then
  IFS=';' read -ra infos <<<"$INFO"
  for one in "${infos[@]}"; do
    mark
    cmd story scene play info "$one"
    pause 4 # settle: the resource loads (the first ask answers "loading, ask again"; nothing says when it is loaded)
    cmd story scene play info "$one"
    pause 3 # settle: the second ask's answer in before the note
    note "$(since | grep -E 'scene play: info' | tail -1 | sed 's/.*scene play: //')"
  done
else
  mark
  pmark
  cmd story scene play info "$scene"
  pause 3 # settle: the resource loads (the first ask answers "loading, ask again"; nothing says when it is loaded)
  cmd story scene play info "$scene"
  await 'scene play: info: [^ ]+: ' 2 >/dev/null || true
  note "$(since | grep -E 'scene play: ' | tail -8 | sed 's/.*scene play: //' | tr '\n' '|')"
  cmd story scene play cast on
  # Workspots the scene puts our V in are a puppet's own fallback today
  # (activities.md: a puppet has no workspot component; the pose stream
  # shows the pose): noted, not what this looks at.
  allow_fallback "workspot not entered"
  # shellcheck disable=SC2086 # (no entry: none passed)
  cmd story scene play "$scene" $entry
  expect 'scene play: (playing|refused)' 15
  since | has -E 'scene play: playing' || fail "the scene did not start: $(since | grep -E 'scene play: refused' | tail -1 | sed 's/.*scene play: //')"
  # CHOOSE=N: from pair N on, the scene's interaction choice is taken (its
  # key, F), so the scene goes on past it.
  chose=0
  # The scene may move or turn our V: the partner turns to it again (put
  # 1.2 m in front of it when it stands farther than 2 m) before each pair.
  for i in $(seq 1 "$shots"); do
    pause "$period" # settle: paces the pairs, PERIOD s apart
    if [ -n "${CHOOSE:-}" ] && [ "$i" -ge "$CHOOSE" ] && [ "$chose" -lt "${CHOICES:-3}" ]; then
      $game key 33 >/dev/null || true
      chose=$((chose + 1))
    fi
    pcmd prompts face "${FACE:-}"
    pause 1 # settle: the screenshots show the partner turned to our V
    shotpair "pair-scene-look-$i"
  done
  cmd story scene play state
  await 'scene play: state: ' 2 >/dev/null || true
  note "$(since | grep -E 'scene play: |scene: ' | tail -12 | sed 's/.*\] //' | tr '\n' '|')"
  note "partner: $(psince | grep -E 'scene: |subtitle|voice|watch camera|camera' | tail -12 | sed 's/.*\] //' | tr '\n' '|')"
  cmd story scene play stop
  cmd story scene play cast off
  pause 3 # settle: the scene's end runs out before the end's checks (the watchdog, the registry; no line says it ended)
fi
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
