# Two games, our own look through the host's eyes: in a moment of the host's the frame says whose eyes, the guest turns the picture to the left, it stays as the host turns, eases back to the host's view by itself, and the frame goes with the moment
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# remote-views.md, "Our own look through their eyes". The host's test moment
# (story spectate on) stands in for a story's. To look at, the pictures that end
# in -partner (the guest's):
#   eyes-host-frame  a mark in each corner, "NAME'S EYES" at the top with its own
#                    key under it, over nothing the game draws
#   eyes-host-left   the picture turned a quarter left of the host's, the
#                    host's own not
#   eyes-host-back   the host's view again
#   eyes-host-gone   the guest's own eyes, no frame
ensure host
partner_join
staged
mark
pmark
cmd story spectate on
expect 'spectate: test moment on' 5
# (Out of the host's company the eyes are offered, not taken: the key.)
if ! pawait 'spectate: watching .*our V parked' 8 >/dev/null; then
  pcmd story spectate choose
  expect_partner 'spectate: watching .*our V parked' 10
fi
expect_partner 'spectate: watching through the host.s camera \(fov' 10
expect_partner "gaze: frame up: .+'s eyes, the key back (in it|in the hint bar)" 3
pause 1 # settle: the black lifted
pquery whose gaze
expect_value "$whose" '~' '^theirs 0.0 0.0'
shotpair eyes-host-frame
# ---- a quarter left, the host turning meanwhile ----
pcmd story spectate turn 90 0
await_pvalue whose '~' '^our own (89|9[01])' 3 gaze
shotpair eyes-host-left
at "$(spot test-field | awk '{ print $1, $2, $3, $4 + 30 }')"
# ---- left alone: back ----
await_pvalue whose '~' '^theirs 0.0 0.0' 8 gaze
shotpair eyes-host-back
cmd story spectate off
expect_partner 'gaze: frame gone' 15
expect_partner 'spectate: our own (V|camera) again' 15
pquery whose gaze
expect_value "$whose" = off
shotpair eyes-host-gone
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
