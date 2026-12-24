# A real tutorial popup that stops the game, closed by the player's key: the game shows its own popup and sets its stop; the others hear our V "in a menu" while it is up and out once it closes; the host's world runs on under it
# shellcheck shell=bash disable=SC2317,SC2154
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode idle --body male
expect 'joined \(player [0-9]+' 20
expect 'controller handed to the engine' 20
# Out of any menu first: our presence's menu bit (1) clear.
expect_peer 'player 1 presence: health [0-9]+ %, flags 0x[0-9a-f]*[02468ace]$' 15
# The vehicle-buying tutorial (full screen, pauseGame, closed by input).
# While the save has not seen it, its quest raises it (the fact
# vehicles_buying_tutorial); after that, until the game restarts, the
# command shows it as the quest node does. Either way the popup on screen
# is the game's own (time.md).
query had fact vehicles_buying_tutorial
query off fact disable_tutorials
echo "  vehicles_buying_tutorial $had, disable_tutorials $off (0 and 0: its quest raises it)"
mark
cmd time tutorial vehicles_buying_tutorial onscreens/tutorials_new/vehicle_buying
expect 'time: test tutorial (by its quest|as its quest node shows it)' 5
happened "$(since | grep -cE 'time: test tutorial (by its quest|as its quest node shows it)' || true)" 'tutorial shown'
expect "presence: our V in a menu for the others, by the popup's (stop \(UI_TutorialPopup\)|blackboard)" 10
expect_peer 'player 1 presence: health [0-9]+ %, flags 0x[0-9a-f]*[13579bdf]$' 5
expect 'time: world speed (0\.9[0-9]|1\.0)[0-9]* over the test' 5
shot time-tutorial
# Still up 3 s later: only the player's key closes it.
pause 3
reject 'presence: our V out of any menu for the others'
# C (close_tutorial; Escape would also open the pause menu if the popup
# missed it): the game's own close (CloseTutorial, OnPopupCloseRequest,
# the controller's OnUninitialize) clears both the blackboard and the stop.
mark
$game key 46 >/dev/null
expect 'presence: our V out of any menu for the others' 8
expect_peer 'player 1 presence: health [0-9]+ %, flags 0x[0-9a-f]*[02468ace]$' 5
reject 'watchdog: game thread silent'
