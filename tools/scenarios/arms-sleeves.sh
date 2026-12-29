# A partner's gorilla arms under long sleeves: nothing of the forearm comes through a coat or two jackets, the hands whole; a coat that ends at the elbow leaves the forearm as it is
# shellcheck shell=bash
# regression: passed in game 2026-12-27 (a man's and a woman's, 973458376)
# (players.md "Arm cyberware".) BODY=female: hers. To look at, 1.6 m away
# (arms-sleeves-*): `long` the purple coat it came through at both elbows,
# `jacket` and `suit` two more; both hands whole, and no gap between cuff and
# hand. `elbow`: a coat to the elbow, the bare forearms of their usual size.
# `blades`: the purple coat with mantis blades, out as ever. `brand`: a styled
# pair of arms under it.
ensure host
cmd weather mod 24h_weather_sunny
cmd test arms holster
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
wears() { # NAME SEED ARMS LINE [ARGS...]
  local name=$1 seed=$2 arms=$3 line=$4
  shift 4
  mark
  peer join "$address" --mode front --body "${BODY:-male}" --look random --seed "$seed" --arms "$arms" --ahead 1.6 "$@"
  expect "arms: player [0-9]+'s Items\\.[A-Za-z]+ on its body: [1-9][0-9]* keys" 40
  [ -z "$line" ] || expect "$line" 10
  pause 2 # settle: the arms out, drawn as they are now
  aim_at_partner ours tandem-peer
  shot "arms-sleeves-$name"
  reject 'the forearms of its .* were not found'
  [ -n "$line" ] || reject 'forearms small'
  pkill -x tandem-peer || true
  expect 'marker: player [0-9]+ removed' 45
}
small="pose stream: player [0-9]+'s forearms small, under a sleeve 0\\.[45][0-9] m to the side"
# The seeds' coats: peer/sim/src/looks.cpp, the second line.
wears long 7 gorilla "$small"
wears jacket 24 gorilla "$small"
wears suit 35 gorilla "$small"
wears brand 7 gorilla "$small" --arms-style brand
wears elbow 10 gorilla ""
wears blades 7 mantis ""
reject 'watchdog: game thread silent'
