# A real tutorial popup that would stop the game, on screen in a session: the host's world and clock run on under it, the others hear our V "in a menu" while it is up and out once the player's key closes it
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-24 (round 3, instance c)
# The popup is the game's own (PopupsManager's, its stop set by its own
# controller), asked for as a quest node asks. Until 2026-12-24 the quest's
# fact was set and that counted as "shown": the quest has no way from the fact
# to the popup, and the street stood empty in the picture.
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode idle --body male
expect 'joined \(player [0-9]+' 20
expect 'controller handed to the engine' 20
# Out of any menu first: our presence's menu bit (1) clear.
expect_peer 'player 1 presence: health [0-9]+ %, flags 0x[0-9a-f]*[02468ace]$' 15
# Its pace before (time-menus).
expect_peer 'host clock [0-9]+ s: [0-9]+ game s in [0-9.]+ s \(rate [0-9.]+\)' 35
before=$(grep -o 'rate [0-9.]*' "$peer_log" | tail -1 | cut -d' ' -f2)
# No street fight may down our V while it reads (V was in combat in round 2).
cmd god on
query popup popup
[ "$popup" = hidden ] || fail "a tutorial popup is up before the test's: $popup"
mark
# The vehicle-buying tutorial (full screen, pauseGame, closed by input).
cmd time tutorial onscreens/tutorials_new/vehicle_buying
expect 'time: test tutorial asked for as its quest node does' 5
# On screen, from the popup's own widget, never from what asks for it.
start=$SECONDS
until query popup popup && [[ $popup == shown* ]] || ((SECONDS - start >= 15)); do
  sleep 0.5 # settle: asked again, no line says a widget of the game's is drawn
done
pause 1.5 # settle: its opening animation; no line says it ended
shot time-tutorial
query popup popup
up=0
[[ $popup != shown* ]] || up=1
happened "$up" 'tutorial popup of the game on screen'
# (Our mod's act, said once a session: noted, neither counted nor expected. A
# stop we failed to take away is what the pace below fails on.)
note "the popup's stop taken away: $(since | grep -cE 'time: a menu \(UI_TutorialPopup\) would slow the shared world: unset' || true) line(s)"
expect "presence: our V in a menu for the others, by the popup's (stop \(UI_TutorialPopup\)|blackboard)" 10
expect_peer 'player 1 presence: health [0-9]+ %, flags 0x[0-9a-f]*[13579bdf]$' 5
# The world under it: at full speed as it opened (a second from the command),
# measured again now that it is up, no slow motion on; the clock the mock
# player hears keeps its pace across two of its 10 s updates.
expect 'time: world speed (0\.9[0-9]|1\.0)[0-9]* over the test' 5
query slowed dilation
expect_value "$slowed" = no
mark
cmd time speed
expect "time: our world's speed measured" 5
expect 'time: world speed (0\.9[0-9]|1\.0)[0-9]* over the test' 5
# (The first update after now still measures from before the popup, its opening
# hitch in it: 81 game s in 11.5 s, 2026-12-26. The second is the test.)
updates=$(grep -c 'host clock [0-9]* s: ' "$peer_log" || true)
start=$SECONDS
until [ "$(grep -c 'host clock [0-9]* s: ' "$peer_log" || true)" -ge $((updates + 2)) ] || ((SECONDS - start >= 40)); do
  pause 1 # settle: the popup held open across two of the host clock's 10 s updates (the time is the test)
done
[ "$(grep -c 'host clock [0-9]* s: ' "$peer_log" || true)" -ge $((updates + 2)) ] || fail "the mock heard no two updates of the host's clock within 40 s"
during=$(grep -o 'rate [0-9.]*' "$peer_log" | tail -1 | cut -d' ' -f2)
# (A stop is 0, a slow motion far below half; one sample alone spread 7.0 to 8.1.)
awk -v b="$before" -v d="$during" 'BEGIN { exit !(d >= 0.5 * b) }' ||
  fail "the host's clock slowed while the popup was open: rate $during, $before before"
# Still up all that time: only the player's key closes it.
query popup popup
expect_value "$popup" '~' '^shown'
reject 'presence: our V out of any menu for the others'
# C (close_tutorial; Escape would also open the pause menu if the popup
# missed it): the game's own close (CloseTutorial, OnPopupCloseRequest,
# the controller's OnUninitialize) clears both the blackboard and the stop.
mark
$game key 46 >/dev/null
await_value popup = hidden 8 popup
expect 'presence: our V out of any menu for the others' 8
expect_peer 'player 1 presence: health [0-9]+ %, flags 0x[0-9a-f]*[02468ace]$' 5
reject 'watchdog: game thread silent'
