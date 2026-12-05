# As a host: the prop V looks at, pushed by our V, moves and comes to rest in the mock guest's view where it lies here
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-29 (sweep)
# Where: PROPS_AT (a fixture or "X Y Z [YAW]": V looking at a placed prop
# with a physics body, a bin, a crate, a chair; unset: found in game,
# find_prop).
# Verdict: the rest the mock guest heard is where our body lies (within
# 0.25 m, test query prop), nothing holds it here, and the engine told our
# game of the prop's touches (PhysicalCollisionEvent: props.md, Open).
# To look at: the prop tumbling as alone.
ensure host
# A physics prop: the known one (PROP_KNOWN), else PROPS_AT, the spot found last, else each
# fixture, eight headings at each (find_prop).
find_prop
prop=$(since | grep -oE 'props: looks at [0-9a-f]+' | tail -1 | awk '{ print $4 }')
note "prop $prop"
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
expect 'joined \(player [0-9]+' 30
pause 3 # settle: the joined guest takes in our world before the push (no line shows it)
cmd props push "$prop"
expect "props: pushed $prop at [0-9.]+ m/s: ours" 5
expect_peer "prop $prop moves at \\(" 10
expect_peer "prop $prop at rest at \\(" 20
read -r rx ry rz < <(tail -n +$((peer_mark + 1)) "$peer_log" | grep -oE "prop $prop at rest at \([-0-9. ]+\)" | tail -1 | sed 's/.*(//; s/)//')
query body prop "$prop"
read -r bx by bz how _ <<<"$body"
expect_value "$how" = still
apart=$(awk -v a="$bx" -v b="$by" -v c="$bz" -v x="$rx" -v y="$ry" -v z="$rz" 'BEGIN { printf "%.3f", sqrt((a - x) ^ 2 + (b - y) ^ 2 + (c - z) ^ 2) }')
note "our body at $bx $by $bz, the guest's rest at $rx $ry $rz: $apart m apart"
expect_value "$apart" '<' 0.25
shot props-host
cmd props
expect 'props: here: [1-9][0-9]* touch\(es\)' 5
reject 'props: player [0-9]+ moves'
reject 'watchdog: game thread silent'
