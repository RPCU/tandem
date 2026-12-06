# As a host: our V pushes a world node's body (a cardboard piece by the test field, no entity), our game finds it moving and follows it, and it comes to rest in the mock guest's view where it lies here
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-29 (sweep; an entity prop then)
# Where: the sectors' data (node_prop: tools/scenarios/placed.txt), 14 m
# from where the test reset leaves V.
# Verdict: our game finds the pushed body moving (ours: we run the area)
# and follows it; the rest the mock guest heard is where our body lies
# (within 0.25 m, test query prop), nothing holds it here.
# To look at: the cardboard piece tumbling as alone.
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
expect 'joined \(player [0-9]+' 30
pause 3 # settle: the joined guest takes in our world before the push (no line shows it)
node_prop
mark
# Our V's push, as a touch: the body flies; no touch is told of a node, so
# our game must find it moving.
cmd props push 2 toward "$prop/$prop_part"
expect "props: pushed node $prop/$prop_part at [0-9.]+ m/s: ours" 5
expect "props: $prop part $prop_part moves here: ours to say" 5
expect_peer "prop $prop moves at \\([-0-9. ]+\\), part $prop_part\$" 10
expect_peer "prop $prop at rest at \\([-0-9. ]+\\), part $prop_part\$" 20
read -r rx ry rz < <(tail -n +$((peer_mark + 1)) "$peer_log" | grep -oE "prop $prop at rest at \([-0-9. ]+\), part $prop_part\$" | tail -1 | sed 's/.*(//; s/).*//')
query body prop "$prop/$prop_part"
read -r bx by bz how _ <<<"$body"
expect_value "$how" = still
apart=$(awk -v a="$bx" -v b="$by" -v c="$bz" -v x="$rx" -v y="$ry" -v z="$rz" 'BEGIN { printf "%.3f", sqrt((a - x) ^ 2 + (b - y) ^ 2 + (c - z) ^ 2) }')
note "our body at $bx $by $bz, the guest's rest at $rx $ry $rz: $apart m apart"
expect_value "$apart" '<' 0.25
shot props-host
cmd props
expect 'props: here: .* [1-9][0-9]* node touch\(es\)' 5
reject 'props: player [0-9]+ moves'
reject 'watchdog: game thread silent'
