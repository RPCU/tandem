# A tutorial popup that stops the game is read as in a menu: the others hear our V "in a menu" while it is up, and the host's world runs on under it
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-23 (instance a, main d5a9c5aad)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode idle --body male
expect 'joined \(player [0-9]+' 20
expect 'controller handed to the engine' 20
# Out of any menu first: our presence's menu bit (1) clear.
expect_peer 'player 1 presence: health [0-9]+ %, flags 0x[0-9a-f]*[02468ace]$' 15
# The popup up as the game's blackboard says it (its settings' pauseGame),
# held 4 s: the mock player hears the menu bit set, then cleared once it
# closes; the host's world keeps its speed (its own stop is unset there,
# time-menus).
mark
cmd time menu popup 4
expect 'time: test menu popup for 4(\.0+)? s' 5
expect "presence: our V in a menu for the others, by the popup's blackboard" 5
expect_peer 'player 1 presence: health [0-9]+ %, flags 0x[0-9a-f]*[13579bdf]$' 5
expect 'time: world speed (0\.9[0-9]|1\.0)[0-9]* over the test' 5
# Marked while the popup is still up (3 s left): the clear comes a tick
# after the close, before a mark taken after 'test menu over' (12:38,
# 2026-12-23: the peer's flags 0 fell before that mark).
mark
expect 'time: test menu over' 8
expect 'presence: our V out of any menu for the others' 5
expect_peer 'player 1 presence: health [0-9]+ %, flags 0x[0-9a-f]*[02468ace]$' 5
reject 'watchdog: game thread silent'
