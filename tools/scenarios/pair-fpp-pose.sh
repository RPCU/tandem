# Two games: our V said to sit in q101's wheelchair (first-person anim sets only): the partner hides our puppet; said to lie on q101's floor (base rigs too): the partner plays it; a screenshot of each game each time
# shellcheck shell=bash disable=SC2154
# regression: passed in game 2026-12-20 (sweep, instances a and c)
# needs two games
# To look at (two pairs of screenshots): in the wheelchair pair, the
# partner's screen has no puppet of ours (no body lying or T-posed where we
# stand); in the floor pair, our puppet lies on the floor on the partner's
# screen (once puppets play workspots: the seated-pose branch).
ensure host
# Until puppets have a workspot component of their own (the seated pose for
# scene workspots, another branch), the partner's puppet of ours cannot play
# the floor.
allow_fallback 'workspot not entered'
partner_join
# The partner 2.5 m in front of our V, facing it.
query here position
read -r x y z yaw <<<"$here"
read -r px py pyaw < <(awk -v x="$x" -v y="$y" -v w="$yaw" 'BEGIN { r = w * 3.14159265 / 180
  printf "%.2f %.2f %.1f\n", x - 2.5 * sin(r), y + 2.5 * cos(r), w + 180 }')
pat "$px $py $z $pyaw"
mark
pmark
# The wheelchair (fnv1a64 of its path, as tools/archive/rdar.py hashes it).
cmd busy workspot 3264821666763472163
expect 'activities: \(test\) our V busy in a workspot in workspot 3264821666763472163' 5
expect_partner 'poses: player [0-9]+.s workspot 3264821666763472163: first person only' 20
expect_partner 'poses: player [0-9]+: hidden, a first-person pose' 5
pause 2 # settle: the screenshots show our V seated, no puppet of ours on the partner's
shot pair-fpp-wheelchair-host
shot_file=$(pgame shot pair-fpp-wheelchair-partner) || fail "no screenshot of the partner"
mkdir -p "$out"
cp "$shot_file" "$out/"
# patterns: the label "activities: puppet N" reaches NpcAnims.reds' line through TandemSpot.Step, deeper than the collector follows
reject_partner 'activities: puppet [0-9]+ (has no workspot component|could not take workspot)'
# The floor: authored for the base rigs.
cmd busy workspot 2989155388837911441
expect_partner 'poses: player [0-9]+.s workspot 2989155388837911441: authored for this body' 20
# Held 3 s after the wheelchair (poses::kPoseHoldUs), then played.
expect_partner 'poses: player [0-9]+: plays its workspot' 10
pause 3 # settle: the screenshots show our V and its puppet on the floor
shot pair-fpp-floor-host
shot_file=$(pgame shot pair-fpp-floor-partner) || fail "no screenshot of the partner"
cp "$shot_file" "$out/"
cmd busy off
expect_partner 'poses: player [0-9]+: its own body' 15
reject_partner 'degraded: fallback pose data unread'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
