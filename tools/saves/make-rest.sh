# Makes the other saves of the library from "field", each saved in turn: crowd, sentry, car-road, netrunner, rich (docs/architecture/saves-library.md)
# shellcheck shell=bash disable=SC2154
# save: field fresh
# After make-base (it loads field in the running game: that way of loading a
# save is tried here first). MAKE="crowd rich": only these.
# To look at: save-NAME.png for each.
source tools/saves/keep.bash
ensure off saves=on
wanted=" ${MAKE:-crowd sentry car-road netrunner rich} "
want() { [[ $wanted == *" $1 "* ]]; }
if want crowd; then
  at kabuki-market
  keep crowd
fi
if want sentry; then
  at turret-yard
  keep sentry
fi
at test-field
if want car-road; then
  cmd test make car Vehicle.v_sport2_quadra_type66_player
  expect 'test make: car Vehicle.v_sport2_quadra_type66_player owned true' 5
  keep car-road
fi
if want netrunner; then
  cmd test make build MaxStealthHacker
  expect 'test make: build MaxStealthHacker asked for' 5
  pause 15 # settle: its cyberware installed, its quickhacks in the deck
  keep netrunner
fi
if want rich; then
  cmd test make build MaxSkillsAllWeapons
  expect 'test make: build MaxSkillsAllWeapons asked for' 5
  pause 15 # settle: its weapons and cyberware in place
  for arm in Items.StrongArms Items.NanoWires Items.ProjectileLauncher Items.MantisBlades; do
    cmd test give "$arm"
    expect "test give: $arm given" 10
  done
  cmd test query vitem cash 500000
  expect 'test query: vitem cash 500000 = given' 5
  cmd test arms holster
  pause 3 # settle: hands empty
  keep rich
fi
