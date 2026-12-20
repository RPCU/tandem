# Two games: our V buys at the vending machine beside both Vs; what it drops falls from the machine on both screens, and the partner picks its copy up: gone from ours
# shellcheck shell=bash disable=SC2317,SC2153 # (SC2153: $RECORD is tools/scenario.sh's)
# regression: passed in game 2026-12-20 (sweep, instances a and c)
# needs two games
# parity.md row 25, loot.md "A vending machine's sale": the buyer's game drops
# it, the partner's copy of the machine drops its own, the first V to pick
# one up keeps it.
# Where: a vending machine 2 to 30 m from V (find_spot vending), V 2 m from it.
# To look at: the can falling into the machine's tray on both screens.
ensure host
find_spot vending 2 30
partner_join
cmd device goto vending 2
cmd where
expect 'where: [-0-9.]+ ' 5
read -r x y z < <(since | grep -oE 'where: [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $2, $3, $4 }')
pat "$(awk -v x="$x" 'BEGIN { print x + 1.0 }') $y $z"
mark
pmark
cmd loot vend
expect "loot vend: bought $RECORD at machine [0-9a-f]+" 10
expect "loot: machine [0-9a-f]+ dropped our $RECORD: shared, token [0-9]+" 15
expect 'loot: our drop \(token [0-9]+\) is world item [0-9]+' 10
expect 'loot: world item [0-9]+ \(ours\) found in our world' 10
expect_partner 'loot: world item [0-9]+ from player [0-9]+: dropped by our machine [0-9a-f]+' 15
expect_partner 'loot: world item [0-9]+ found in our world' 10
shotpair pair-vending-can
# The partner picks its copy up: the host grants it, ours goes.
pcmd loot take
expect_partner 'loot take: world item [0-9]+, true' 10
expect_partner "loot: world item [0-9]+ stack 0 \($RECORD x1\) is ours" 15
expect "loot: .* took world item [0-9]+ stack 0 \($RECORD x1\): 1 removed from our copy" 15
reject_partner 'loot: world item [0-9]+: our copy never showed up'
reject 'watchdog: game thread silent'
