# A partner comes back from a glamdoc with other arms: they are changed on the body it has, never a new one, its drawn ones out or away; the partner is seen the whole time
# shellcheck shell=bash disable=SC2154
# (players.md "Arm cyberware"; core puppets::ArmsAlone.) It was gone for 1.5 s
# at each change of style (white-1, 2026-12-27): its body was built again. To
# look at (arms-swap-*): the same partner before and after, one pair of hands,
# never none or two; -during-*, four stills over the change, a body in each.
ensure host
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
cmd test arms holster
changes() { # NAME ARGS...
  local name=$1 i armed
  shift
  mark
  peer join "$address" --mode front --body male --look random --seed 7 --arms gorilla --ahead 2 --arms-change 14 "$@"
  expect "arms: player [0-9]+'s Items.StrongArms on its body: [1-9][0-9]* keys" 40
  pause 2 # settle: dressed, its arms as they will be before the change
  shot "arms-swap-$name-before"
  mark
  expect_peer 'arms change: our look sent again' 30
  for i in 1 2 3 4; do shot "arms-swap-$name-during-$i"; done
  expect 'look: entity [0-9a-f]+: its arms alone are others, [1-9][0-9]* keys for [1-9][0-9]*, on the same body' 10
  pause 3 # settle: a new body, or a second pair, would be there by now
  query armed arms
  shot "arms-swap-$name-after"
  reject 'their look changed: its body built again'
  reject 'look twice'
}
leaves() {
  pkill -x tandem-peer || true
  expect 'marker: player [0-9]+ removed' 45
}
changes out
expect_value "$armed" '~' '^Items.StrongArms own 0 hands 4 '
leaves
changes away --holster-at 8
expect_value "$armed" '~' '^none own [1-9]'
leaves
happened 2 'arms changed on the body they are on'
reject 'watchdog: game thread silent'
