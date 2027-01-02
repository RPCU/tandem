# Two games: one container, the same items in it on both, taken by the partner: gone from ours; put in by the host's world: in both; taken by both at once: one has it, the other gives it back
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# loot.md, "Shared loot"; parity.md row 27. To look at, in $out: the two loot
# windows (pair-loot-box) list the same items, and the partner's taking empties
# ours while it is open (pair-loot-box-taken).
ensure host
partner_join
cmd loot goto
expect 'loot near: thing 0:[0-9]+, .* [1-9][0-9]* item' 10
read -r thing x y < <(since | grep -oE 'loot near: thing 0:[0-9]+, .* at [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | sed -E 's/.*thing 0:([0-9]+),.* at ([-0-9.]+) ([-0-9.]+) [-0-9.]+$/\1 \2 \3/')
cmd where
expect 'where: [-0-9.]+ ' 5
read -r vx vy vz < <(since | grep -oE 'where: [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $2, $3, $4 }')
# The partner beside our V, as far from the container.
pat "$(awk -v v="$vx" -v x="$x" -v y="$y" -v w="$vy" 'BEGIN { print v + (w - y) * 0.6 }') $(awk -v v="$vy" -v x="$x" -v w="$vx" 'BEGIN { print v - (w - x) * 0.6 }') $vz"
pause 4 # settle: the partner's copy streams in, asks, and holds the list
mark
pmark
cmd loot near
expect "loot near: thing 0:$thing, .* state 2, " 5
pcmd loot near
expect_partner "loot near: thing 0:$thing, .* state 2, " 5
# The same lines on both: records, quantities, seeds, quality.
ours=$(since | grep -oE 'loot near:   .*' | grep -v '(quest)' | sort)
theirs=$(psince | grep -oE 'loot near:   .*' | grep -v '(quest)' | sort)
[ "$ours" = "$theirs" ] || fail "not the same items: ours [$ours], the partner's [$theirs]"
shotpair pair-loot-box
# The partner takes all: gone from ours.
pcmd loot empty
expect_partner 'loot empty: [0-9a-f]+: true' 5
expect 'loot: player [0-9]+ took 0x[0-9a-f]+ x[0-9]+ of thing 0:' 10
expect 'loot: thing 0:.* change\(s\) to our copy, 0 stack' 10
shotpair pair-loot-box-taken
# The host's world puts one in: in both; both take it at once: one keeps it.
mark
pmark
cmd loot put Items.FirstAidWhiffV0
expect 'loot put: .*' 5
expect_partner 'loot: thing 0:.* change\(s\) to our copy, 1 stack' 10
cmd loot empty &
pcmd loot empty
wait
expect 'loot empty: [0-9a-f]+: true' 5
expect_partner 'loot empty: [0-9a-f]+: true' 5
pause 3 # settle: both claims answered
lost=$({
  since
  psince
} | grep -cE 'loot: Items.FirstAidWhiffV0 x1 went to .* first: 1 given back') || true
took=$(since | grep -cE 'loot: player [0-9]+ took 0x[0-9a-f]+ x1 of thing 0:') || true
[ "$took" -eq 1 ] || fail "$took took it, not one"
[ "$lost" -eq 1 ] || fail "$lost gave it back, not one"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
