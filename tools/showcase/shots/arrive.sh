# Shot 1, the hook (3 s kept): evening at Kabuki market, Rook jogs in from 14 m and stops beside Nova; filmed from Nova's eyes
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
source tools/showcase/shots/common.sh
place=${PLACE:-kabuki-market}
showcase_session
at "$place"
start=$(offset "$place" 14 1.6)
stop=$(offset "$place" 1.8 1.6)
pat "$start"
pause 3 # settle: Rook's puppet at its start on our game before the take
# Nova's view: on Rook at its start, then easing to where it stops (the
# pilot's look, eased in and out as a player's turn).
read -r sx sy sz _ <<<"$start"
read -r ex ey ez _ <<<"$stop"
look=$(
  pilot_file look <<P
limit 30
act look $sx $sy $(awk -v z="$sz" 'BEGIN { print z + 1.5 }') 3
wait 2.5
act look $ex $ey $(awk -v z="$ez" 'BEGIN { print z + 1.6 }') 8
wait 8
P
)
rec_start ours
pause 1
pilot_bg ours "$look"
looker=$!
# Rook jogs to Nova's side and turns to it (pwalk: the navmesh's walk, the
# pad's stick: no teleport).
pwalk "$ex $ey $ez $(yaw_to "$stop" "$(spot "$place")")" jog
pause 3
wait "$looker" || true
rec_stop
