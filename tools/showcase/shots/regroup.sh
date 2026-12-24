# Shot 11 (7 to 9 s kept): Rook far off in the city; Nova offers everyone to join it, the game's notice on Rook's screen, Rook accepts, the travel's fade, and Rook lands beside Nova and turns to it; filmed from Rook's eyes
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
# As pair-regroup-seated (passed 2026-12-23) and pair-regroup-lift
# (2026-12-22): the offer and the accept are the co-op menu's own calls
# ("regroup offer" / "regroup accept": what its rows do), the notice and
# the travel the mod's own. Rook's landing is the travel's, not a
# teleport of the shot's.
place=${PLACE:-kabuki-east-road}
far=${FAR:-drake-ave}
showcase_session
at "$place"
pat "$(offset "$far" 0 0)"
pause 5 # settle: Rook stands in its own street, far from Nova
mark
pmark
rec_start partner
pause 2 # lead-in: Rook's street, alone
cmd regroup offer
expect 'travel: offered everyone to join us \(offer [0-9]+, reason 1\)' 10
expect_partner 'travel: showing offer [0-9]+ of Nova' 15
pause 3 # the offer read on Rook's screen (the game's notice, with its binding)
pcmd regroup accept
expect_partner 'travel: arrived next to Nova' 60
expect_partner 'travel: screen restored' 10
# Rook turns to Nova, as a player looks for its partner on landing.
query ours position
read -r nx ny nz _ <<<"$ours"
look=$(
  pilot_file rook-look <<P
limit 10
act look $nx $ny $(awk -v z="$nz" 'BEGIN { print z + 1.6 }') 2.5
wait 2.5
P
)
pilot_bg partner "$look"
pause 4 # Nova beside Rook in Rook's view
rec_stop
query ours position
pquery theirs position
read -r ox oy _ <<<"$ours"
read -r tx ty _ <<<"$theirs"
note "Rook landed $(awk -v a="$ox" -v b="$oy" -v c="$tx" -v d="$ty" 'BEGIN { printf "%.1f", sqrt((a - c) ^ 2 + (b - d) ^ 2) }') m from Nova"
