# Two games: a partner beside an officer our game runs gets no star while it does nothing, one when it hits that officer once, lightly, as alone; the star by its crime score is told apart
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# police.md, "Crimes: the game's own checks": an officer's copy never raises
# the partner's level by itself (round-1, 2026-12-24: it did, 0.2 s after the
# copies came), but one the partner hit counts.
# The hits are the partner's, through its own damage pipeline (npc punch), on
# the copy alone. Alone, any hit on an officer gives the star at once
# (NPCPuppet.OnDamageReceived: reason EnterCombat); the crime score takes
# hits over 1 % of its health and needs a threshold, which one hit of this
# kind may not reach in vanilla either: said, not judged.
officer=Character.prevention_police_shotgun_wa
ganger=Character.rcr_sixthstreet_hooligan_melee1_knife_wa
ensure host
partner_join
cmd god on
pcmd god on
read -r x y z yaw <<<"$(spot test-field)"
at test-field
# ---- (3) officers' copies come beside a fight, nobody touches them ----
# As on round-1: three officers our game runs stand there and a ganger fights
# our V when the partner arrives; their copies come with their brains still
# on. Three arrivals at most, until one turned on the partner's V by itself:
# stopped at the first word (Anger.reds) or at the star's door (Police.reds).
# None did: nothing was guarded, and "no star" proves nothing.
turned=0 copy=''
turns() { psince | grep -cE "anger: a copy turned on our V by itself, refused: $officer|police: an officer's copy turned on our V by itself: not counted" || true; }
for _ in 1 2 3; do
  pat kabuki-market
  mark
  cmd npc spawn 3 "$officer"
  expect 'npc spawn: 3 gangers ahead' 5
  cmd npc spawn 1 "$ganger"
  expect 'npc spawn: 1 gangers ahead' 5
  await_report 10 "npc attitude: target npc [1-9][0-9]* $ganger " npc attitude target
  npc=$(since | sed -nE "s/.*npc attitude: target npc ([0-9]+) $ganger .*/\\1/p" | tail -1)
  cmd npc attitude provoke "$npc"
  expect "npc attitude: our npc $npc provoked by our V: 2" 5
  pmark
  pat "$(awk -v x="$x" 'BEGIN { print x + 7 }') $y $z $yaw"
  pause 10 # settle: time-based: ten seconds beside them, doing nothing
  psynced
  turned=$((turned + $(turns)))
  reject_partner 'police: our V gets heat'
  [ "$turned" = 0 ] || break
  cmd npc spawn clear
  pause 2 # settle: the bodies gone before the next ones; no line shows the last
done
note "happened $turned times an officer's copy turned on the partner's V by itself"
if [ "$turned" = 0 ]; then
  note "part (3) is NOT DECIDED: no copy turned by itself in three arrivals, so nothing was guarded"
else
  echo "  ok (partner): no star from a copy's own turn, $turned time(s)"
fi
# One officer alone for the hits: no fight beside it.
cmd npc spawn clear
pause 11 # settle: time-based: the fight over, and past the 10 s an act counts
mark
cmd npc spawn 1 "$officer"
expect 'npc spawn: 1 gangers ahead' 5
for _ in $(seq 1 20); do
  npc_spots copy partner "$x $y $z" 30 "$officer"
  [ -z "$copy" ] || break
  sleep 0.5
done
[ -n "$copy" ] || fail "the officer never came to the partner's game"
copy=$(head -1 <<<"$copy" | cut -d' ' -f1)
# star_after DAMAGE VAR: one hit of the partner's on the copy; the reason of
# the first star it brings within 10 s ("" none), how many hits it dealt.
hits=0
star_after() {
  local _line
  pmark
  pcmd npc punch "$1" npc "$copy"
  expect_partner "combat: hit on proxy $copy for " 5
  psynced
  hits=$((hits + $(psince | grep -c "combat: hit on proxy $copy for " || true)))
  _line=$(pawait 'police: our V gets heat \(' 10 || true)
  _line=${_line#*gets heat (}
  printf -v "$2" '%s' "${_line%%)*}"
}
# ---- (2) one light hit, under 1 % of its health: no crime score ----
light=''
star_after 2 light
note "a light hit: ${light:-no star}"
# ---- (1) one harder hit, from no star again ----
if [ -n "$light" ]; then
  pcmd police calm
  expect_partner 'police: our wanted level 0 ' 60
fi
pause 11 # settle: time-based: past the 10 s an act of our V counts
hard=''
star_after 40 hard
note "a harder hit: ${hard:-no star}$([ "$hard" = EnterCombat ] && echo ', from the officer again, not the crime score')"
note "happened $hits hits the partner's V dealt the copy"
shot pair-police-copy
pshot pair-police-copy-partner
pcmd police calm
cmd npc spawn clear
cmd god off
pcmd god off
[ "$light" = EnterCombat ] ||
  fail "the partner hit the officer and got no star from it (${light:-none}): alone, any hit on an officer gives one"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
