# Two games: an NPC of ours and both Vs in one lift, up and down: the partner's copy of the NPC, in a workspot as the first ride begins, and each V's puppet stand in the other game's cabin all the way
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# Where: DEVICES_AT (a fixture or "X Y Z": a lift within 200 m; default
# h11-basement, its lift 64 m off, testing.md "Fixtures").
# A session of 2027-01-01 (All Foods): Jackie, leaning in the lift, stayed on
# the floor he left, 6 m from his owner's, until he got up.
# To look at: on both screens, the NPC and the other V stand still on the
# cabin's floor, neither sinking in nor hanging over it, both ways.
ensure host
at "${DEVICES_AT:-h11-basement}"
partner_join
moved device goto lift
expect 'devices: at lift [0-9a-f]+ LiftControllerPS: ' 10
lift=$(since | sed -nE 's/.*devices: at lift ([0-9a-f]+) LiftControllerPS: .*/\1/p' | tail -1)
note "the lift: $lift"
cmd device floor 0
await_value ride '~' '^at floor 0$' 60 device "$lift" ride
query here position
read -r x y z _ <<<"$here"
pat "$(awk -v x="$x" 'BEGIN { print x + 0.8 }') $y $z"
pnear lift "$lift"
await_pvalue pride '~' '^at floor 0$' 30 device "$lift" ride
cmd device lift npc
expect "lifts: an NPC beside our V in $lift" 5
pause 6 # settle: the NPC shared, its copy standing on the partner's game
# As Jackie leant there: the partner's copy in the workspot he was in.
pmark
pcmd device lift spot 12398106986106329824
expect_partner 'lifts: the nearest proxy put in workspot [0-9]+: [1-9][0-9]*' 5
pause 2 # settle: in it
# A way each: who rode, and how far over the cabin's floor each stood.
stood() {
  local who=$1 log=$2 low high
  read -r low high < <($log | sed -nE "s/.*lifts: $who [0-9]+ rode $lift for [0-9.]+ s, (-?[0-9.]+) to (-?[0-9.]+) m over its floor.*/\1 \2/p" | tail -1)
  note "$who on $log: ${low:-?} to ${high:-?} m over our cabin's floor"
  expect_value "$(awk -v a="${low:-0}" -v b="${high:-99}" 'BEGIN { print b - a }')" '<' 0.3
}
way() {
  mark
  pmark
  cmd device floor "$1"
  await_value ride '~' "^at floor $1$" 60 device "$lift" ride
  await_pvalue pride '~' "^at floor $1$" 10 device "$lift" ride
  expect "lifts: player [0-9]+ rode $lift for " 15
  expect_partner "lifts: player [0-9]+ rode $lift for " 15
  expect_partner "lifts: proxy [0-9]+ rode $lift for " 15
  stood player since
  stood player psince
  stood proxy psince
}
pmark
way 1
expect_partner 'npcs: proxy [0-9]+ rides a lift with its owner: out of its workspot' 5
shot pair-lift-npc-up
pshot pair-lift-npc-up-partner
way 0
happened 2 'rides of an NPC with both Vs'
compare devices "$lift"
reject_partner "devices: $lift LiftControllerPS will not become"
reject_partner 'consistency: proxy [0-9]+ was .* put back'
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
