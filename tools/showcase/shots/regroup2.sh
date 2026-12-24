# Shot 11 retaken (2026-12-24 15:5x: Nova strolls along the shops, turns to Rook within 1 s of the landing, both walk off together; before, 22:5x: Rook at an open view or an empty street, weapon away, the invitation readable 2 s, accepted; after the cut he lands facing Nova, she faces him, the recording holds 4 s more; evening; a still of Rook's start checked first). Before: Rook far off in the city; Nova offers everyone to join it, the game's notice on Rook's screen, Rook accepts, the travel's fade, and Rook lands beside Nova and turns to it; filmed from Rook's eyes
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
# Nova strolls along the lit shops (the call's way, call.sh: yaw + 180,
# turned 45 degrees towards the shops) while Rook is away: the coordinator,
# 15:5x, Nova stiff with its back turned on Rook's arrival in take 1.
side=${REGROUP_SIDE:-1}
yaw=$(spot "$place" | awk '{ print $4 }')
face=$(awk -v y="$yaw" -v s="$side" 'BEGIN { print y + 180 + 45 * s }')
way=$(awk -v y="$yaw" 'BEGIN { print y + 180 }')
at "$(offset "$place" 0 0 "$face")"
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
sx=$(awk -v s="$side" 'BEGIN { printf "%.2f", -0.2 * s }')
half=$(awk -v x="$sx" 'BEGIN { printf "%.2f", x * 0.5 }')
# Nova's stroll lasts until Rook lands: stopped then (SIGTERM: the pilot
# lets go of the pad), and Nova turns to Rook at once.
stroll=$(
  pilot_file nova-stroll <<P
limit 75
stick left $half 0.12 0.5
stick left $sx 0.22
wait 1.5
$(ease right "$(awk -v s="$side" 'BEGIN { print 0.2 * s }')" 0 1.2)
wait 2.5
$(ease right "$(awk -v s="$side" 'BEGIN { print -0.22 * s }')" 0.02 1.4)
wait 3
$(ease right "$(awk -v s="$side" 'BEGIN { print 0.16 * s }')" -0.02 1.2)
wait 3
$(ease right "$(awk -v s="$side" 'BEGIN { print -0.14 * s }')" 0 1.2)
wait 60
P
)
rec_start partner ours
pilot_bg partner "$wander"
wander_p=$!
pilot_bg ours "$stroll"
stroll_p=$!
pause 2 # lead-in: Rook's street, alone, Rook walking and looking round
cmd regroup offer
expect 'travel: offered everyone to join us \(offer [0-9]+, reason 1\)' 10
expect_partner 'travel: showing offer [0-9]+ of Nova' 15
pause 3 # the offer read on Rook's screen (the game's notice, with its binding): 2 s and more
wait "$wander_p" || true
pcmd regroup accept
expect_partner 'travel: arrived next to Nova' 60
kill -TERM "$stroll_p" 2>/dev/null || true
wait "$stroll_p" || true
query ours position
pquery theirs position
read -r nx ny nz _ <<<"$ours"
read -r tx ty tz _ <<<"$theirs"
# Both walk off together along the street, 30 m ahead of Nova.
read -r wx wy <<<"$(awk -v x="$nx" -v y="$ny" -v w="$way" 'BEGIN { r = w * atan2(1, 1) / 45; printf "%.2f %.2f\n", x - 30 * sin(r), y + 30 * cos(r) }')"
rz=$(awk -v z="$nz" 'BEGIN { print z + 1.6 }')
tz2=$(awk -v z="$tz" 'BEGIN { print z + 1.6 }')
# Nova turns to Rook within a second of the landing (the pilot's face is
# eased), a beat face to face, then turns up the street and walks; Rook
# looks to Nova, steps in and follows a beat later: two rhythms.
turn=$(
  pilot_file nova-turn <<P
limit 15
optional face $tx $ty $tz2 tolerance 8 timeout 1.5
wait 1.2
$(ease right "$(awk -v s="$side" 'BEGIN { print 0.1 * s }')" 0.03 0.6)
optional face $wx $wy $rz tolerance 10 timeout 1.6
stick left 0 0.15 0.4
stick left 0 0.3
wait 4
stick left 0 0.15 0.3
stick left 0 0
P
)
look=$(
  pilot_file rook-look <<P
limit 15
optional face $nx $ny $rz tolerance 6 timeout 1.8
stick left 0 0.2 0.5
stick left 0 0
wait 0.9
optional face $wx $wy $rz tolerance 10 timeout 1.8
stick left 0 0.15 0.4
stick left 0 0.32
wait 4
stick left 0 0.15 0.3
stick left 0 0
P
)
pilot_bg ours "$turn"
turn_p=$!
expect_partner 'travel: screen restored' 10
pilot_bg partner "$look"
look_p=$!
wait "$turn_p" || true
wait "$look_p" || true
pause 1
rec_stop
query ours position
pquery theirs position
read -r ox oy _ <<<"$ours"
read -r tx ty _ <<<"$theirs"
note "Rook ended $(awk -v a="$ox" -v b="$oy" -v c="$tx" -v d="$ty" 'BEGIN { printf "%.1f", sqrt((a - c) ^ 2 + (b - d) ^ 2) }') m from Nova"
