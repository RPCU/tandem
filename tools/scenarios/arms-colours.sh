# A partner with a glamdoc's arms in colours of their own, green and magenta, on our game whose V has no style: the plates in their colours while they are here, ours handed back as they leave, nothing asked for a partner without a style
# shellcheck shell=bash disable=SC2034
# The renderer has one pair of colours for the scene (research appearance.md
# §13.462): core's puppets::SceneArmColours says whose. Our V must have no
# glamdoc style on.
# To look at (arms-colours-*): `with`, green and magenta on the Mox's fists;
# `again`, blue and yellow; `plain`, neither; our own hands and the world the
# same in all, `after` as `before`.
ensure host
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
cmd weather mod 24h_weather_sunny
cmd test arms holster
pause 6 # settle: the sun out, our hands empty
shot arms-colours-before
joins() { # NAME ARGS...
  local name=$1
  shift
  peer join "$address" --mode front --body male --look random --seed 7 --arms gorilla "$@" --ahead 3
  expect "arms: player [0-9]+'s Items.StrongArms on its body: [1-9][0-9]* keys" 40
  pause 3 # settle: the arms out, a look at the colours each second
  aim_at_partner ours tandem-peer
  shot "arms-colours-$name"
}
leaves() {
  pkill -x tandem-peer || true
  expect 'marker: player [0-9]+ removed' 45
}
# No style: nothing is handed to the game.
mark
joins plain --arms-style plain
reject 'arm colours:'
leaves
mark
joins with --arms-style brand
expect "arm colours: player [0-9]+'s, our V has no style" 5
leaves
expect "arm colours: our own V's again" 10
mark
joins again --arms-style brand --arms-colours 0000FF,FFFF00
expect "arm colours: player [0-9]+'s, our V has no style" 5
leaves
expect "arm colours: our own V's again" 10
shot arms-colours-after
happened 2 "partners' styled arms in their own colours"
reject 'watchdog: game thread silent'
