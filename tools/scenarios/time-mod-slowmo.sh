# As the host, a slow motion of no reason we know (another mod's) is shared as a time bubble, still while the game's HUD is hidden: our world slowed, the guest told of a bubble, both back when it ends
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-29 (sweep)
# time.md, "A mod's slow motion is a bubble too" (Unexplained); `time other`
# sets a dilation under a reason none of ours follows, as such a mod does.
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
expect 'joined \(player [0-9]+' 20
expect 'controller handed to the engine' 20
mark
cmd time other 0.5 12
expect 'time: test dilation 0\.50* for 12(\.0+)? s \(as tandemTestOther\)' 5
# The game's own time system: dilated, by no reason of ours.
query slowed dilation
expect_value "$slowed" = yes
expect 'time: our abilities 4 \(world speed 0.5' 5
# The guest's side: a bubble of that speed around our V (abilities 0x4).
expect_peer 'player 1: time abilities 0x4 \(world speed 0\.50?\)' 10
# The game's HUD hidden meanwhile (a scene, a menu, our V downed): the
# mod's slow motion, shared before at that speed, stays shared
# (TimeBubbles::CoveredSlow; it stopped there in 0.4.0).
cmd presence hud hudhidden on
expect 'hud: hudhidden forced on' 5
pause 2 # settle: two of the time system's checks under the hidden HUD; no line says one passed
reject 'time: our abilities 0 '
cmd presence hud hudhidden auto
expect 'time: test dilation over' 15
query after dilation
expect_value "$after" = no
expect 'time: our abilities 0 ' 5
expect_peer 'player 1: time abilities 0x0' 10
reject 'watchdog: game thread silent'
