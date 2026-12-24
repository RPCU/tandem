# Shot 1, the hook (3 s kept): evening on Kabuki's east road, Rook jogs in from 14 m and stops beside Nova; filmed from Nova's eyes
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
# (Not Kabuki market: its navmesh walk to Nova ran on the level below,
# z 8 under the market's 12, and stuck there, arrive take 1, 2026-12-23.)
place=${PLACE:-kabuki-east-road}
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
# Rook jogs straight back along the street to Nova's side and turns to it
# (the pilot's pad: no teleport, no navmesh path to stray onto another
# level), then faces Nova.
read -r nx ny _ <<<"$(spot "$place")"
jog=$(
  pilot_file jog <<P
limit 40
needs veh == 0
walk $ex $ey within 0.8 pace jog timeout 20
face $nx $ny tolerance 15 timeout 6
P
)
pgame pilot run "$jog" >"$out/pilot-partner-jog.log" 2>&1 || fail "Rook's jog did not get there: $(grep -E 'FAIL' "$out/pilot-partner-jog.log" | tail -1)"
pause 3
wait "$looker" || true
rec_stop
