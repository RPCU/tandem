# A partner with a woman's V on our man's game: each of the four arm cyberwares drawn in her hands shows, her own arms hidden under it, and hers again once put away (BODY=male: a man's, by the engine's own way)
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-26 (#1376)
# The engine puts drawn arms on a body for our own V's sex alone (research
# appearance.md §13.517): hers had none (arms-host, combat-throw-launcher,
# fpp-pose-wheelchair, 2026-12-25). Our V must be a man for what this tests;
# the scenario says which way each arm took.
# To look at (arms-woman-*): two hands, never four or none, dark skin as the
# rest of her, the blades out, the monowire, the launcher on her left arm.
ensure host
body=${BODY:-female}
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
query armed clothes dress
cmd weather mod 24h_weather_sunny
cmd test arms holster
pause 6 # settle: the sun out, our hands empty
shown=0
missed=()
for arm in mantis gorilla monowire launcher; do
  case $arm in
  mantis) record=Items.MantisBlades ;;
  gorilla) record=Items.StrongArms ;;
  monowire) record=Items.NanoWires ;;
  launcher) record=Items.ProjectileLauncher ;;
  esac
  mark
  peer join "$address" --mode front --body "$body" --look random --seed 7 --arms "$arm" --ahead 3 --holster-at 14
  expect 'player [0-9]+: their look \(1[0-9] keys scheduled' 40
  [ "$body" != female ] || expect "arms: player [0-9]+'s $record on its body \(the other sex than our V's\): [1-3] keys" 20
  on_her=''
  for _ in $(seq 1 25); do
    query on_her arms
    grep -qE "^$record own 0 hands [1-9]" <<<"$on_her" && break
    sleep 0.3 # settle: asked again, no line says a mesh is drawn
  done
  if grep -qE "^$record own 0 hands [1-9]" <<<"$on_her"; then
    shown=$((shown + 1))
  else
    missed+=("$record drawn: '$on_her'")
  fi
  pause 3 # settle: she stands with them drawn
  aim_at_partner ours tandem-peer
  shot "arms-woman-$arm"
  # Put away: her own arms alone.
  for _ in $(seq 1 60); do
    query on_her arms
    grep -qE '^none own [1-9][0-9]* hands 0 ' <<<"$on_her" && break
    sleep 0.3 # settle: asked again, no line says a mesh is gone
  done
  grep -qE '^none own [1-9][0-9]* hands 0 ' <<<"$on_her" || missed+=("$record put away: '$on_her'")
  note "$arm away: $on_her"
  pause 1.2 # settle: her hands down
  shot "arms-woman-$arm-away"
  pkill -x tandem-peer || true
  expect 'marker: player [0-9]+ removed' 45
done
for miss in "${missed[@]}"; do note "NOT AS IT SHOULD: $miss"; done
((${#missed[@]} == 0)) || fail "${#missed[@]} of her arms' looks: ${missed[0]}"
happened "$shown" "arm cyberwares drawn by a ${body} V"
reject 'watchdog: game thread silent'
