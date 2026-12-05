# As a guest: the mock host moves the prop V looks at (held to its word, then at its rest), and our V's push on it is the host's to give
# shellcheck shell=bash disable=SC2317,SC2154
# Where: PROPS_AT (as props-host: V looking at a placed prop with a physics
# body; unset: found in game, find_prop).
# Verdict: our body is held while the host moves it, then lies at each rest
# the host told (within 0.25 m, test query prop), given back to our physics
# (not kinematic); our push reached the host, which moved it.
# To look at: no stutter while held, no hop at the rest.
ensure join
# A physics prop: the known one (PROP_KNOWN), else PROPS_AT, the spot found last, else each
# fixture, eight headings at each (find_prop).
find_prop
read -r prop px py pz < <(since | grep -oE 'props: looks at [0-9a-f]+ .* part 0 at [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $4, $(NF - 2), $(NF - 1), $NF }')
note "prop $prop at $px $py $pz"
peer host --mode front --body male --prop "$prop:$px,$py,$pz@20"
expect 'in the session as player' 30
# The host's word: held while it moves, then put at its rest.
expect "props: player [0-9]+ moves $prop part 0: held to its word" 50
expect "props: player [0-9]+'s $prop part 0 at rest at \\(" 10
# Its rest as the host told it, and our body there.
rest_of() { tail -n +$((peer_mark + 1)) "$peer_log" | grep -oE "prop $prop: at rest at \([-0-9. ]+\), told" | sed -n "${1}p" | sed 's/.*(//; s/).*//'; }
check_rest() {
  local rx ry rz bx by bz how kin apart
  read -r rx ry rz < <(rest_of "$1")
  [ -n "$rz" ] || fail "the host told no rest $1 of prop $prop"
  query body prop "$prop"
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
cmd props push "$prop"
expect "props: pushed $prop at [0-9.]+ m/s: another game runs our area" 5
expect "props: our V pushed $prop part 0, [0-9.]+ m/s: asked its owner" 5
expect_peer "player [0-9]+ pushed prop $prop at \\(" 10
expect_peer "prop $prop: at rest at \\(.*\\), told" 10
pause 2 # settle: our body put at the host's second rest (its line here is the first's too)
check_rest 2
shot props-guest-push
reject 'watchdog: game thread silent'
