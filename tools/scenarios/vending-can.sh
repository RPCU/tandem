# Our V buys at a vending machine: what it drops is a shared world item named by its machine, and the player who takes it has it: gone from ours
# shellcheck shell=bash disable=SC2317,SC2153 # (SC2153: $RECORD is tools/scenario.sh's)
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# parity.md row 25, loot.md "A vending machine's sale"; the partner's machine
# drop is pair-vending-can's.
# Where: a vending machine 2 to 30 m from V (find_spot vending), V 2 m from it.
ensure host
find_spot vending 2 30
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male --take-items 3
expect 'joined \(player [0-9]+' 20
cmd device goto vending 2
cmd loot vend
expect "loot vend: bought $RECORD at machine [0-9a-f]+" 10
expect "loot: machine [0-9a-f]+ dropped our $RECORD: shared, token [0-9]+" 15
expect 'loot: our drop \(token [0-9]+\) is world item [0-9]+' 10
expect_peer 'world item [0-9]+ from player 1: 1 stack\(s\), .*, dropped by machine [0-9a-f]+' 10
expect 'loot: world item [0-9]+ \(ours\) found in our world' 10
expect_peer 'claimed world item [0-9]+ stack 0' 10
expect "loot: tandem-peer took world item [0-9]+ stack 0 \($RECORD x1\): 1 removed from our copy" 10
reject 'watchdog: game thread silent'
