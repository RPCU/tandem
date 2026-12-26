# A guest who had done the host's quest is paid its XP and eddies, never its items: every reward of the game with items has its copy without them, and one given leaves the item where it was
# shellcheck shell=bash disable=SC2317,SC2154
# docs/architecture/quest-carryover.md, "Edge cases, ruled" (HelperPay.reds;
# whose pay it is: core carry::Ledger, tests/carryover_test.cpp).
ensure host
mark
cmd story helper
expect 'helper pay: [0-9]+ rewards, ([1-9][0-9]*) with items: \1 copied without them, XP and eddies kept' 20
query money money
cmd story helper give
expect 'helper pay: gave .*: [0-9]+ of its item held' 5
before=$(since | grep -oE 'helper pay: gave .*' | tail -1 | sed 's/.*: \([0-9]*\) of.*/\1/')
sleep 2 # settle: the reward is an event on V, no line says it was paid
query paid money
expect_changed "$money" "$paid" up
cmd story helper look
expect "helper pay: looked at .*: $before of its item held" 5
reject 'watchdog: game thread silent'
