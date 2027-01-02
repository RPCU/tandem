# As a guest: a container the host's world has not in it: its list is ours, what the host takes of it leaves our copy, what we take is said
# shellcheck shell=bash disable=SC2317
# loot.md, "Shared loot". The mock host's world has no container: the list is
# the asker's (loot::Book, Absent). Its V takes the first stack 20 s after.
ensure join
peer host --mode front --body male --loot-claim 20
expect 'in the session as player' 30
cmd loot goto
expect 'loot near: thing 0:[0-9]+, .* state [0-9], [1-9][0-9]* item' 10
expect_peer "loot 0:[0-9a-f]+: asked about, not in our world: their list is everyone's" 15
cmd loot near
expect 'loot near: thing 0:[0-9]+, .* state 2, [1-9][0-9]* item' 10
shot loot-box
# The host's V takes one: gone from our copy.
expect_peer 'loot 0:[0-9a-f]+: our V takes 0x' 30
expect 'loot: player 1 took 0x[0-9a-f]+ x[0-9]+ of thing 0:' 10
expect 'loot: thing 0:.* change\(s\) to our copy' 10
# Ours: one put in and taken again, or what is left, a claim each.
cmd loot empty
expect '(loot empty: [0-9a-f]+: true|loot empty: nothing with something in it)' 5
reject 'watchdog: game thread silent'
