# As a host: our V pushes a world node's body before any guest; a mock guest that joins later hears where it rests, from the session's record
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-06 (ingame-test, instances a and c)
# Where: the sectors' data (node_prop, as props-host).
# Verdict: the late guest's welcome carries the body's rest (the host's
# record), within 0.25 m of where our body lies.
# To look at: nothing moves when the guest arrives.
ensure host
node_prop
mark
# Alone in our session: ours to follow, the record ours.
cmd props push 2 toward "$prop/$prop_part"
expect "props: pushed node $prop/$prop_part at [0-9.]+ m/s: ours" 5
expect "props: $prop part $prop_part moves here: ours to say" 5
expect "props: $prop part $prop_part at rest at \\(.*\\): told" 20
query body prop "$prop/$prop_part"
read -r bx by bz how _ <<<"$body"
expect_value "$how" = still
# The guest comes after: the record is all it hears of the piece.
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
expect 'joined \(player [0-9]+' 30
expect_peer "prop $prop at rest at \\([-0-9. ]+\\), part $prop_part\$" 15
read -r rx ry rz < <(tail -n +$((peer_mark + 1)) "$peer_log" | grep -oE "prop $prop at rest at \([-0-9. ]+\), part $prop_part\$" | tail -1 | sed 's/.*(//; s/).*//')
apart=$(awk -v a="$bx" -v b="$by" -v c="$bz" -v x="$rx" -v y="$ry" -v z="$rz" 'BEGIN { printf "%.3f", sqrt((a - x) ^ 2 + (b - y) ^ 2 + (c - z) ^ 2) }')
note "our body at $bx $by $bz, the late guest's rest at $rx $ry $rz: $apart m apart"
expect_value "$apart" '<' 0.25
shot props-late-guest
reject 'props: player [0-9]+ moves'
reject 'watchdog: game thread silent'
