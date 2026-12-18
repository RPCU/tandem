# As a guest: the mock host moves a world node's body near V (held to its word, then at its rest), and our V's push on it is the host's to give
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-06 (ingame-test, instance a)
# Where: the sectors' data (node_prop, as props-host: a cardboard piece by the test
# field, a world node's body, no entity).
# Verdict: our body is held while the host moves it, then lies at each rest
# the host told (within 0.25 m, test query prop), given back to our physics
# (not kinematic); our push reached the host, which moved it.
# To look at: no stutter while held, no hop at the rest.
ensure join
node_prop
read -r px py pz <<<"$prop_at"
peer host --mode front --body male --prop "$prop/$prop_part:$px,$py,$pz@20"
expect 'in the session as player' 30
# The host's word: held while it moves, then put at its rest.
expect "props: player [0-9]+ moves $prop part $prop_part: held to its word" 50
expect "props: player [0-9]+'s $prop part $prop_part at rest at \\(" 10
# Its rest as the host told it, and our body there.
# Our part's only: the pile's other pieces settle once ours moves, each a
# touch our game asks the host to give (props.md, The rule), and the mock
# tells their rests too (2026-12-06: part 2's taken for part 1's, 3.1 m off).
rest_of() { tail -n +$((peer_mark + 1)) "$peer_log" | grep -oE "prop $prop part $prop_part: at rest at \([-0-9. ]+\), told" | sed -n "${1}p" | sed 's/.*(//; s/).*//'; }
check_rest() {
  local rx ry rz bx by bz how kin apart
  read -r rx ry rz < <(rest_of "$1")
  [ -n "$rz" ] || fail "the host told no rest $1 of prop $prop"
  query body prop "$prop/$prop_part"
  read -r bx by bz how _ kin _ <<<"$body"
  expect_value "$how" = still
  expect_value "$kin" = false
  apart=$(awk -v a="$bx" -v b="$by" -v c="$bz" -v x="$rx" -v y="$ry" -v z="$rz" 'BEGIN { printf "%.3f", sqrt((a - x) ^ 2 + (b - y) ^ 2 + (c - z) ^ 2) }')
  note "our body at $bx $by $bz, the host's rest at $rx $ry $rz: $apart m apart"
  expect_value "$apart" '<' 0.25
}
check_rest 1
shot props-guest-rest
# Our V's push: ours moves at once, the host gives its real one the same.
cmd props push 2 toward "$prop/$prop_part"
expect "props: pushed node $prop/$prop_part at [0-9.]+ m/s: another game runs our area" 5
expect "props: our V pushed $prop part $prop_part, [0-9.]+ m/s: asked its owner" 5
expect_peer "player [0-9]+ pushed prop $prop part $prop_part at \\(" 10
expect_peer "prop $prop part $prop_part: at rest at \\(.*\\), told" 10
pause 2 # settle: our body put at the host's second rest (its line here is the first's too)
check_rest 2
shot props-guest-push
reject 'watchdog: game thread silent'
