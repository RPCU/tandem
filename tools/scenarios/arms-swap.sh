# A partner comes back from a glamdoc with other arms: they are changed on the body it has, never a new one, its drawn ones out or away, seated in a car or down; as many parts on it as on a body that came with them
# shellcheck shell=bash disable=SC2154
# (players.md "Arm cyberware"; core puppets::ArmsAlone.) It was gone for 1.5 s
# at each change of style (white-1, 2026-12-27): its body was built again. To
# look at (arms-swap-*): the same partner before and after, one pair of hands,
# never none or two; -during-*, four stills over the change, a body in each.
# The parts that hang from no other are counted (`test query loose puppet`,
# research appearance.md §13.533): what the change takes off must leave them.
ensure host
address="$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450
cmd test arms holster
partner() {
  peer join "$address" --body male --look random --seed 7 "$@"
}
dressed() { expect 'player [0-9]+: shown [0-9.]+ s after its look' 40; }
# changes NAME: the change that comes, on the body that is there.
changes() {
  local name=$1 i
  shot "arms-swap-$name-before"
  mark
  expect_peer 'arms change: our look sent again' 40
  for i in 1 2 3 4; do shot "arms-swap-$name-during-$i"; done
  expect 'look: entity [0-9a-f]+: its arms alone are others, [1-9][0-9]* keys for [1-9][0-9]*, on the same body' 10
  pause 3 # settle: a new body, or a second pair, would be there by now
  shot "arms-swap-$name-after"
  reject 'their look changed: its body built again'
  reject 'look twice'
}
leaves() {
  pkill -x tandem-peer || true
  expect 'marker: player [0-9]+ removed' 45
}
# A body that comes with the new arms: what the others must have in the end.
mark
partner --mode front --ahead 2 --arms-change 0
expect_peer 'arms change: our look sent again' 30
dressed
pause 3 # settle: its look on, or changed at once
query came loose puppet
leaves
# Its arms away.
mark
partner --mode front --ahead 2 --arms-change 14
dressed
pause 2 # settle: its parts on
query plain loose puppet
changes away
query away loose puppet
query armed arms
expect_value "$armed" '~' '^none own [1-9]'
leaves
# Its gorilla arms drawn.
mark
partner --mode front --ahead 2 --arms gorilla --arms-change 14
expect "arms: player [0-9]+'s Items.StrongArms on its body: [1-9][0-9]* keys" 40
pause 2 # settle: its arms out
query outplain loose puppet
changes out
query outnow loose puppet
query armed arms
expect_value "$armed" '~' '^Items.StrongArms own 0 hands 4 '
leaves
# In a car.
mark
partner --mode drive --vehicle Vehicle.v_standard25_mahir_supron_player --seat seat_front_right --drive-seconds 60 --arms-change 25
expect 'seated in seat_front_right' 40
pause 3 # settle: seated, its parts on
query seatplain loose puppet
changes seated
query seated loose puppet
await_value seat '~' 'seat_front_right [0-9]+$' 5 mounted puppet
leaves
# Down.
mark
partner --mode front --ahead 2 --go-down 8 --arms-change 16
expect 'revive: tandem-peer is down' 40
pause 2 # settle: lying
query downplain loose puppet
changes down
query down loose puppet
leaves
# Ten changes on one body, its arms drawn all along: what each puts on goes
# again (our own V's piled up when its style changed as its arms went away:
# the engine takes off by the style of that moment, we by what we put on).
spawners() { # how many fx_spawner of the drawn arms the last count named
  since | grep -aoE 'loose parts \(puppet\): .*' | tail -1 | grep -oE '(^| )fx_spawner(\*[0-9]+)?' |
    sed -E 's/.*\*//; s/.*fx_spawner/1/' || echo 0
}
mark
partner --mode front --ahead 2 --arms gorilla --arms-change 14 --arms-again 6
expect "arms: player [0-9]+'s Items.StrongArms on its body: [1-9][0-9]* keys" 40
pause 2 # settle: its arms out
query tenplain loose puppet
fx0=$(spawners)
expect_peer 'arms change: our look sent again with its plain arms \(10\)' 90
pause 4 # settle: plain again, its arms back out
query tendone loose puppet
fx=$(spawners)
swaps=$(since | grep -acE 'its arms alone are others' || true)
note "ten changes: $tenplain then $tendone, fx_spawner $fx0 then $fx, $swaps on the same body"
[ "$swaps" -ge 10 ] || fail "$swaps of 10 changes on the same body"
reject 'their look changed: its body built again'
expect_value "$tendone" = "$tenplain"
expect_value "${fx:-0}" = "${fx0:-0}"
leaves
# (Each "ALL LOOSE".)
note "parts, and those that hang from no other: a body that came with them $came; away $plain then $away; out $outplain then $outnow; seated $seatplain then $seated; down $downplain then $down"
expect_value "$away" = "$came"
more=$((${came##* } - ${plain##* })) sat=$((${seated##* } - ${seatplain##* })) lay=$((${down##* } - ${downplain##* }))
drawn=$((${outnow##* } - ${outplain##* }))
expect_value "$sat" = "$more"
expect_value "$lay" = "$more"
[ "$drawn" -le $((more + 4)) ] || fail "drawn arms: $outplain before, $outnow after: the old ones stay"
happened 5 'arms changed on the body they are on'
reject 'watchdog: game thread silent'
