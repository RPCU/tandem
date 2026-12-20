# As the host, a guest's control quickhacks on the host's NPCs, Cripple Movement then Weapon Glitch: uploaded, landed on the real NPC by the host
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance a)
# combat-coverage.md ("Control quickhacks"): the upload and its effect go to
# the NPC's owner, which runs them (hacks-upload's path). Records from 2.51's
# TweakDB (tools/archive/tweakdb.py, 2026-12-19): each hack's completion
# effects name its status effect (QuickHack.LocomotionMalfunctionHack:
# BaseStatusEffect.LocomotionMalfunction; QuickHack.WeaponMalfunctionHack:
# BaseStatusEffect.WeaponMalfunction).
# To look at: the NPC limping, then its gun jamming.
ensure host
for hack in QuickHack.LocomotionMalfunctionHack:BaseStatusEffect.LocomotionMalfunction \
  QuickHack.WeaponMalfunctionHack:BaseStatusEffect.WeaponMalfunction; do
  action=${hack%%:*}
  effect=${hack#*:}
  mark
  cmd npc spawn 2
  expect 'npc spawn: 2 gangers' 10
  pause 3 # settle: the gangers in the world before the join (no line shows it)
  peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode idle --hack-npcs 8 --hit-record Character.kab_tyger_claws_biker1_ranged1_saratoga_ma --hack-action "$action" --hack-effect "$effect"
  expect_peer "upload $action on npc [0-9]+" 30
  expect "hacks: player [0-9]+ uploads $action on npc [0-9]+" 15
  expect "hacks: player [0-9]+'s upload of $action on npc [0-9]+ done" 20
  expect "npcs: [0-9]+ gets $effect from player [0-9]+" 10
  shot "hacks-control-${effect#BaseStatusEffect.}"
  pkill -x tandem-peer
  pause 3 # settle: the guest gone before the next join
done
reject 'combat: attack .* unknown here'
reject 'watchdog: game thread silent'
