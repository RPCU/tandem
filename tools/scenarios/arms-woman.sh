# A partner with a woman's V on our man's game: each of the four arm cyberwares drawn in her hands shows, her own arms hidden under it, and hers again once put away (BODY=male SKIN=05_bl_espresso STYLE=brand: arms-man)
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-26 (#1376)
# The engine puts drawn arms on a body for our own V's sex alone (research
# appearance.md §13.517): hers had none (arms-host, combat-throw-launcher,
# fpp-pose-wheelchair, 2026-12-25), and ours on a man's: a partner's are put
# on by us, in its own skin.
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
own=(--arms-style "${STYLE:-plain}")
[ -z "${SKIN:-}" ] || own+=(--skin "$SKIN")
missed=()
for arm in mantis gorilla monowire launcher; do
  case $arm in
  mantis) record=Items.MantisBlades ;;
  gorilla) record=Items.StrongArms ;;
  monowire) record=Items.NanoWires ;;
  launcher) record=Items.ProjectileLauncher ;;
  esac
  mark
  # (The game's own arms controller, which knows our V's arms alone, is off
  # its body before anything is drawn there.)
  peer join "$address" --mode front --body "$body" --look random --seed 7 --arms "$arm" "${own[@]}" --ahead 3 --holster-at 14
  expect 'player [0-9]+: their look \(1[0-9] keys scheduled' 40
  expect "arms: player [0-9]+'s $record on its body: [1-9][0-9]* keys" 20
  expect "look: entity [0-9a-f]+'s own arms controller silenced \(2 parts\)" 20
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
  shot "${SHOTS:-arms-woman}-$arm"
  # Put away: her own arms alone.
  for _ in $(seq 1 60); do
    query on_her arms
    grep -qE '^none own [1-9][0-9]* hands 0 ' <<<"$on_her" && break
    sleep 0.3 # settle: asked again, no line says a mesh is gone
  done
  grep -qE '^none own [1-9][0-9]* hands 0 ' <<<"$on_her" || missed+=("$record put away: '$on_her'")
  note "$arm away: $on_her"
  pause 1.2 # settle: her hands down
  shot "${SHOTS:-arms-woman}-$arm-away"
  pkill -x tandem-peer || true
  expect 'marker: player [0-9]+ removed' 45
done
for miss in "${missed[@]}"; do note "NOT AS IT SHOULD: $miss"; done
((${#missed[@]} == 0)) || fail "${#missed[@]} of her arms' looks: ${missed[0]}"
happened "$shown" "arm cyberwares drawn by a ${body} V"
reject 'watchdog: game thread silent'
