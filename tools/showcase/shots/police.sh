# Shot 14 (8 to 10 s kept): Rook is wanted (two stars), Nova is not; the NCPD units Nova's game sends come for Rook and leave Nova be; filmed from Nova's eyes, Rook in frame
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
# As pair-police-area (passed 2026-12-16) and pair-police: Rook's wanted
# level set by command ("police heat 2", set up: no crime is filmed; said
# in shots.txt), the units Nova's game sends (it owns the area) and whom
# they go for the game's police AI's. Caption only what shows: the police
# after Rook, not Nova. If the police cars crowd the frame or cover Rook,
# the take is not used.
place=${PLACE:-drake-ave}
showcase_session
# The police back on for this shot (showcase_session keeps them off).
cmd police on
expect 'police: on again for the test' 5
pcmd police on
pcmd god immortal
at "$place"
# Rook 12 m ahead of Nova, facing it: the units come between and around.
there=$(offset "$place" 12 0)
pat "$(echo "$there" | awk -v y="$(yaw_to "$there" "$(offset "$place" 0 0)")" '{ print $1, $2, $3, y }')"
pause 4 # settle: Rook's puppet at its spot on our game
mark
pmark
rec_start ours
pause 2 # lead-in: both standing, no one wanted
pcmd police heat 2
expect_partner 'police: our wanted level 2 ' 15
expect 'police: unit .* out for player [0-9]+' 40
pause 8 # the units arriving and going for Rook
rec_stop
# Never Nova's: our own wanted level stayed 0 through the take.
reject 'police: our wanted level [1-5] '
pcmd police calm
cmd police off
pcmd police off
pcmd god on
