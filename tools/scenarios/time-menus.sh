# The host's menus slow nothing while another player is in the session: its world runs at full speed, the mock player's clock with it
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instance a)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode idle --body male
expect 'joined \(player [0-9]+' 20
expect 'controller handed to the engine' 20
# A menu through a profile (the weapon wheel, the hub menu): its slow motion
# never starts, as vanilla's multiplayer branch has it.
# World speed over one second: 0.9 or more (a hitch read 0.946 on c,
# 2026-12-21); a menu's slow motion is far below.
mark
cmd time menu wheel 3
expect 'time: the radialMenu menu would slow the shared world: refused' 5
expect 'time: test menu wheel for 3(\.0+)? s \(its slow motion refused\)' 5
expect 'time: world speed (0\.9[0-9]|1\.0)[0-9]* over the test' 5
expect 'time: test menu over' 5
mark
cmd time menu hub 3
expect 'time: the hubMenu menu would slow the shared world: refused' 5
expect 'time: world speed (0\.9[0-9]|1\.0)[0-9]* over the test' 5
expect 'time: test menu over' 5
# Menus set by name (the map, a shop's or the stash's screen, a tutorial
# popup, the breach's screen): unset within a frame.
for menu in stash tutorial breach; do
  mark
  cmd time menu "$menu" 3
  expect 'time: a menu \((VendorStash|UI_TutorialPopup|minigame)\) would slow the shared world: unset' 5
  expect 'time: world speed (0\.9[0-9]|1\.0)[0-9]* over the test' 5
  expect 'time: test menu over' 5
done
# The map held 25 s: the clock the mock player hears from the host keeps the
# pace it had before (not a fixed 8: 6.6 game seconds a second on anya,
# 2026-11-21) across two of its 10 s updates. (If the game's clock does not
# follow the world's slow motion at all, this part would pass unfixed: the
# world speed lines above are the measure.)
expect_peer 'host clock [0-9]+ s: [0-9]+ game s in [0-9.]+ s \(rate [0-9.]+\)' 35
before=$(grep -o 'rate [0-9.]*' "$peer_log" | tail -1 | cut -d' ' -f2)
mark
cmd time menu map 25
expect 'time: a menu \(WorldMap\) would slow the shared world: unset' 5
expect 'time: world speed (0\.9[0-9]|1\.0)[0-9]* over the test' 5
pause 22 # settle: the map held open across two of the host clock's 10 s updates (the time is the test)
during=$(grep -o 'rate [0-9.]*' "$peer_log" | tail -1 | cut -d' ' -f2)
awk -v b="$before" -v d="$during" 'BEGIN { exit !(d >= 0.9 * b) }' ||
  fail "the host's clock slowed while its map was open: rate $during, $before before"
expect 'time: test menu over' 15
# None of it reached the mock player as a time bubble (a menu is not a mod's
# slow motion), and nothing the host had left slowed its world.
reject 'time: a slow motion of no reason we know'
reject 'time: an unknown dilation slows the world'
reject_peer 'player 1: time abilities 0x[1-9]'
reject 'watchdog: game thread silent'
