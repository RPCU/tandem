# The guard of a body with too many parts at work on every body: a partner joins dressed, changes its look, draws and puts away its arms while the engine is handed 20 loose parts at a time; its body whole, as many parts on it as without
# shellcheck shell=bash disable=SC2154
# (Research appearance.md §13.533, engine/partsguard.hpp.) The guard only acts
# on a body with over 160 parts that hang from no other, which no ordinary run
# has. To look at: parts-stretch-one and parts-stretch-many are the same body,
# nothing off it, nothing left where it stood before.
ensure host
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
cmd test arms holster
joins() {
  mark
  peer join "$address" --mode front --body male --look random --seed 7 --arms mantis --ahead 2 --holster-at 12
  expect "arms: player [0-9]+'s Items.MantisBlades on its body: [1-9][0-9]* keys" 40
  pause 3 # settle: its arms out
  query armed loose puppet
  aim_at_partner ours tandem-peer
  shot "parts-stretch-$1"
  expect "own arms shown again" 20
  pause 1 # settle: its own arms back
  query away loose puppet
}
leaves() {
  pkill -x tandem-peer || true
  expect 'marker: player [0-9]+ removed' 45
}
cmd test parts stretch 0
joins one
was="$armed, $away"
leaves
cmd test parts stretch 20
query us loose
joins many
expect 'parts guard: a body of [0-9]+ parts, [0-9]+ of them hanging from no other, hung in ([3-9]|[1-9][0-9]) goes' 5
expect_value "$armed, $away" = "$was"
# Our own V, dressed again: the same parts on it.
cmd test arms Items.StrongArms
expect 'test arms: Items.StrongArms .* installed and drawn' 20
pause 3 # settle: the arms out
shot parts-stretch-ours
cmd test arms holster
pause 3 # settle: the arms away
query again loose
note "our V: $us at first, $again after its arms"
leaves
cmd test parts stretch 0
reject 'engine: .*parts guard off'
reject 'watchdog: game thread silent'
