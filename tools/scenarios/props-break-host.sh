# As a host: a part our V's break freed (an entity's body) falls, then our V pushes it, and each time it comes to rest in the mock guest's view where it lies here
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-06 (ingame-test, instance a)
# Where: found in game (break_prop: a breakable with a body near V, broken
# the game's own way; a part it frees that physics moves is the prop).
# Verdict: our game follows the falling part (ours: we run the area); the
# rest the mock guest heard is where our body lies (within 0.25 m, test
# query prop), nothing holds it here; the same after our V's push.
# To look at: the part tumbling as alone.
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
expect 'joined \(player [0-9]+' 30
pause 3 # settle: the joined guest takes in our world before the break (no line shows it)
# A prop as a player makes one: a breakable broken, a part it frees falls.
break_prop
expect "props: $prop part $prop_part moves here: ours to say" 5
check_rest() {
  local rx ry rz bx by bz how apart
  expect_peer "prop $prop at rest at \\([-0-9. ]+\\), part $prop_part\$" 20
  read -r rx ry rz < <(tail -n +$((peer_mark + 1)) "$peer_log" | grep -oE "prop $prop at rest at \([-0-9. ]+\), part $prop_part\$" | tail -1 | sed 's/.*(//; s/).*//')
  query body prop "$prop/$prop_part"
  read -r bx by bz how _ <<<"$body"
  expect_value "$how" = still
  apart=$(awk -v a="$bx" -v b="$by" -v c="$bz" -v x="$rx" -v y="$ry" -v z="$rz" 'BEGIN { printf "%.3f", sqrt((a - x) ^ 2 + (b - y) ^ 2 + (c - z) ^ 2) }')
  note "our body at $bx $by $bz, the guest's rest at $rx $ry $rz: $apart m apart"
  expect_value "$apart" '<' 0.25
}
expect_peer "prop $prop moves at \\([-0-9. ]+\\), part $prop_part\$" 10
check_rest
shot props-host-fell
# Our V's push on it, as a kick: ours to move.
mark
cmd props push "$prop/$prop_part"
expect "props: pushed $prop at [0-9.]+ m/s: ours" 5
check_rest
shot props-host
cmd props
expect 'props: here: .* [1-9][0-9]* followed' 5
note "$(since | grep -oE 'props: here: [0-9]+ touch\(es\)' | tail -1) (PhysicalCollisionEvent: props.md, Open)"
reject 'props: player [0-9]+ moves'
reject 'watchdog: game thread silent'
