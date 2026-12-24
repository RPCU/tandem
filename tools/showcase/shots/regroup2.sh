# Shot 11 retaken (the coordinator, 22:5x: Rook at an open view or an empty street, weapon away, the invitation readable 2 s, accepted; after the cut he lands facing Nova, she faces him, the recording holds 4 s more; evening; a still of Rook's start checked first). Before: Rook far off in the city; Nova offers everyone to join it, the game's notice on Rook's screen, Rook accepts, the travel's fade, and Rook lands beside Nova and turns to it; filmed from Rook's eyes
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
far=${FAR:-arasaka-park}
far=${far//_/ }
still_dir=${HP_STILLS:-}
showcase_session
at "$place"
pat "$(offset "$far" 0 0)"
holster=$(
  pilot_file holster <<P
limit 10
optional act equip holster
wait 1
P
)
pgame pilot run "$holster" >"$out/pilot-partner-holster.log" 2>&1 || true
$game pilot run "$holster" >"$out/pilot-holster.log" 2>&1 || true
pause 4 # settle: Rook stands in its own street, far from Nova
if [ -n "$still_dir" ]; then
  shotpair regroup-still
  cp "$out"/regroup-still*.png "$still_dir"/ 2>/dev/null || true
  rm -f "$still_dir/regroup.go" "$still_dir/regroup.stop"
  for _i in $(seq 1 36); do
    [ -f "$still_dir/regroup.go" ] && break
    [ -f "$still_dir/regroup.stop" ] && fail "the still refused the framing"
    sleep 5
  done
fi
mark
pmark
wander=$(
  pilot_file rook-wander <<P
limit 12
stick left 0.2 0.4
wait 1.2
stick left -0.15 0.3
$(ease right 0.35 0.02 1.0)
stick left 0 0.15
wait 0.6
stick left 0 0
$(ease right -0.45 -0.03 1.1)
wait 0.4
P
)
rec_start partner ours
pilot_bg partner "$wander"
wander_p=$!
pause 2 # lead-in: Rook's street, alone, Rook walking and looking round
cmd regroup offer
expect 'travel: offered everyone to join us \(offer [0-9]+, reason 1\)' 10
expect_partner 'travel: showing offer [0-9]+ of Nova' 15
pause 3 # the offer read on Rook's screen (the game's notice, with its binding): 2 s and more
wait "$wander_p" || true
pcmd regroup accept
expect_partner 'travel: arrived next to Nova' 60
expect_partner 'travel: screen restored' 10
# Nova turns to Rook and Rook to Nova, as players look for each other on
# landing; the recording holds 4 s on both facing.
query ours position
pquery theirs position
read -r nx ny nz _ <<<"$ours"
read -r tx ty tz _ <<<"$theirs"
# Nobody a statue (the sixth cut's take: Nova stood still, its back to
# Rook): each turns to the other by the stick (eased, proportional), Nova
# walks in on a slight curve and glances aside, Rook steps in; two pilots,
# two rhythms.
rz=$(awk -v z="$nz" 'BEGIN { print z + 1.6 }')
face=$(
  pilot_file nova-face <<P
limit 12
wait 0.3
optional face $tx $ty $tz tolerance 8 timeout 2.5
stick left 0.15 0.45
wait 0.9
stick left 0 0.22
wait 0.5
stick left 0 0
$(ease right 0.3 0.04 0.8)
wait 0.7
optional face $tx $ty $tz tolerance 6 timeout 2
wait 1
P
)
look=$(
  pilot_file rook-look <<P
limit 12
optional face $nx $ny $rz tolerance 5 timeout 2.5
stick left -0.1 0.35 0.7
stick left 0 0
wait 0.6
$(ease right -0.22 0.03 0.8)
wait 0.5
optional face $nx $ny $rz tolerance 5 timeout 2
wait 1.5
P
)
pause 7 # both turned (2 s), then 4 s and more on both facing
rec_stop
query ours position
pquery theirs position
read -r ox oy _ <<<"$ours"
read -r tx ty _ <<<"$theirs"
note "Rook landed $(awk -v a="$ox" -v b="$oy" -v c="$tx" -v d="$ty" 'BEGIN { printf "%.1f", sqrt((a - c) ^ 2 + (b - d) ^ 2) }') m from Nova"
