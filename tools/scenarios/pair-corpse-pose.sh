# Two games: our gangers killed and thrown, each partner copy's ragdoll laid as ours lies (every body within 0.3 m, read back from its ragdoll) and none jumps while the partner looks; then a laid copy still moves as the game's own do: a blast beside it, picked up and put down
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-11-28 (#148)
# To look at (the two screenshots): the three bodies lie the same on both
# screens, limbs and heads the same way; none twitches or slides.
ensure host
partner_join
# The partner 2.5 m to our V's right, facing the same way.
query here position
read -r x y z yaw <<<"$here"
yaw=${yaw:-0} # (the test field's: the query gives the place alone)
read -r px py < <(awk -v x="$x" -v y="$y" -v w="$yaw" 'BEGIN { r = w * 3.14159265 / 180
  printf "%.2f %.2f\n", x + 2.5 * cos(r) + 0.8 * sin(r), y + 2.5 * sin(r) - 0.8 * cos(r) }')
pat "$px $py $z $yaw"
mark
pmark
cmd npc spawn 3
expect 'npc spawn: 3 gangers ahead' 10
pause 6 # the partner's copies spawn
cmd test query corpses kill
expect 'corpse test: [1-9] ganger' 10
expect 'corpse: npc [0-9]+ at rest after .* its bodies sent' 20
expect_partner 'corpse: proxy [0-9]+ laid as its owner.s body' 15
pause 20 # settle: the screenshots show every body sent (again if it slid on), laid twice, asleep
shot pair-corpse-host
shot_file=$(pgame shot pair-corpse-partner) || fail "no screenshot of the partner"
mkdir -p "$out"
cp "$shot_file" "$out/"
# The partner looked at them all along: none laid again under its eyes, but
# one far off its place (presence::MayMoveBody).
jumps=$(psince | grep -cE 'corpse: proxy [0-9]+ slid 0[.][0-9]+ m from its owner.s after its lay: laid again' || true)
note "laid again while the partner looked: $jumps"
[ "$jumps" = 0 ] || miss "$jumps copies laid again, less than a metre off, while the partner looked at them"
# It looks away: whatever slid meanwhile is put right.
pat "$px $py $z $(awk -v w="$yaw" 'BEGIN { print w + 180 }')"
pause 8 # settle: each read once a second, laid, read again
pcmd test query corpses
expect_partner 'corpse: sent 0 .*laid [1-9]' 6
expect_partner 'corpse: proxy [0-9]+ (now|last read|not readable|has no copy)' 6
# Every copy of a body we told of, read now from its ragdoll (or its last
# read, once the engine ended its ragdoll): within 0.3 m of our body's.
now=$(psince | grep -E 'corpse: proxy [0-9]+ (now|last read|not readable|has no copy)' || true)
note "partner copies: $(sed -En 's/.*corpse: proxy ([0-9]*) (now|last read) ([-0-9.]*) m.*/\1 \3 m/p' <<<"$now" | tr '\n' ',')"
! grep -q 'has no copy' <<<"$now" || fail "a body we told of has no copy on the partner"
! grep -q 'not readable' <<<"$now" || fail "a copy's ragdoll was never read back on the partner"
copies=0
while read -r m; do
  copies=$((copies + 1))
  awk -v m="$m" 'BEGIN { exit !(m >= 0 && m <= 0.3) }' ||
    fail "a copy lies $m m from our body (more than 0.3 m)"
done < <(sed -En 's/.*corpse: proxy [0-9]* (now|last read) ([-0-9.]*) m from.*/\2/p' <<<"$now")
[ "$copies" -gt 0 ] || fail "no copy's distance from our body was read"
reject 'degraded: fallback corpse pose'
reject_partner 'degraded: fallback corpse pose'

# ---- a laid copy is asleep, not nailed down: a blast, then a pick-up ----
pat "$px $py $z $yaw"
# (The blast is at both Vs' feet.)
cmd god on
pcmd god on
pcmd police off
pause 16 # settle: time-based: past the 15 s a copy is watched and put back
# lies ours|partner VAR NPC: where that game's body of NPC lies (its chest).
lies() {
  local _say=cmd _log=since _mark=mark _wait=expect _at
  if [ "$1" = partner ]; then _say=pcmd _log=psince _mark=pmark _wait=expect_partner; fi
  $_mark
  $_say test query corpses first "$3"
  $_wait "corpse test: proxy $3 lies at " 5
  _at=$($_log | tr -d '\r' | sed -En "s/.*corpse test: proxy $3 lies at ([-0-9. ]+)\$/\1/p" | tail -1)
  printf -v "$2" '%s' "$_at"
}
# pushed blast|shove ours|partner VAR NPC: how far (metres) that game's body
# of NPC moves for it.
pushed() {
  local _from='' _to='' _say=cmd _wait=expect
  if [ "$2" = partner ]; then _say=pcmd _wait=expect_partner; fi
  lies "$2" _from "$4"
  $_say test query corpses "$1" "$4"
  $_wait "corpse test: (a blast beside proxy $4, started true|proxy $4 shoved)" 5
  pause 3 # settle: thrown, and down again
  lies "$2" _to "$4"
  printf -v "$3" '%s' "$(awk -v a="$_from" -v b="$_to" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.2f", sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2) }')"
}
# The same body on both games, nobody's laid one on ours: another body, lying
# another way, moved half as far or twice for the same push (our own first
# 0.06 m on 2026-12-27, 0.13 m on 12-28, and the copy judged was another NPC's).
same=$(sed -En 's/.*corpse: proxy ([0-9]+) (now|last read) .*/\1/p' <<<"$now" | head -1)
# (The copy first: our own body, pushed, would be sent again.)
pushed shove partner copy_shove "$same"
pushed blast partner copy_blast "$same"
pushed shove ours own_shove "$same"
pushed blast ours own_blast "$same"
for push in shove blast; do
  own=own_$push copy=copy_$push
  own=${!own} copy=${!copy}
  note "a $push: npc $same's body moved $own m on our game, its laid copy $copy m on the partner's"
  if awk -v o="$own" 'BEGIN { exit !(o < 0.05) }'; then
    note "a $push moved our own body too little to hold the copy to it"
    continue
  fi
  happened 1 "$push of the same body on both games ($own m, $copy m)"
  awk -v o="$own" -v c="$copy" 'BEGIN { exit !(c >= o / 2) }' ||
    miss "a $push moves our own body $own m and the same body's laid copy $copy m"
done
# ---- a pick-up from too far: its owner refuses, and it lies where it lay ----
pmark
pcmd test query corpses where
expect_partner 'corpse test: proxy [0-9]+ lies at ' 5
read -r taken bx by bz < <(psince | tr -d '\r' | sed -En 's/.*corpse test: proxy ([0-9]+) lies at ([-0-9.]+) ([-0-9.]+) ([-0-9.]+).*/\1 \2 \3 \4/p' | tail -1)
pat "$bx $(awk -v y="$by" 'BEGIN { print y - 9 }') $bz 0"
pmark
pcmd test query corpses pickup
expect_partner "takedowns: host refused our pick up on $taken" 10
expect_partner "corpse: proxy $taken, .* laid as the others see it" 15
pmark
pcmd test query corpses
expect_partner "corpse: proxy $taken now 0([.][0-2][0-9]*)? m " 6
# ---- beside it: taken on the shoulder, and put down ----
pat "$bx $(awk -v y="$by" 'BEGIN { print y - 1.2 }') $bz 0"
pmark
pcmd test query corpses pickup
expect_partner "corpse test: proxy $taken taken on our V.s shoulder" 5
pause 3 # settle: the pick-up's animation
pcmd test query corpses
expect_partner "corpse: proxy $taken carried" 6
shot_file=$(pgame shot pair-corpse-carried) || fail "no screenshot of the partner"
cp "$shot_file" "$out/"
mark
pcmd test query corpses drop
# Its owner's body, let fall there, is read once it rests and told anew.
expect "corpse: npc $taken at rest after .*: its bodies sent" 20
pause 4 # settle: laid on the partner's game, and looked at again
pmark
pcmd test query corpses
expect_partner "corpse: proxy $taken now 0([.][0-2][0-9]*)? m " 6
reject_partner "corpse: proxy $taken carried"
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
