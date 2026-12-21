# As the host, a guest's ultimate quickhacks on the host's NPCs, System Collapse then Suicide: uploaded, landed on the real NPC by the host, and the NPC's end told to the guest
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# combat-coverage.md ("Ultimate quickhacks"): the upload and its effect go
# to the NPC's owner, which runs them (hacks-upload's path). Records as
# vanilla's scripts name them (QuickHack.SystemCollapseLvl3Hack,
# BaseStatusEffect.SystemCollapse; QuickHack.SuicideHackBase,
# BaseStatusEffect.SuicideWithWeapon); Cyberpsychosis's effect is not named
# there, so it is left out.
# To look at: the NPC collapsing, then one turning its weapon on itself.
ensure host
for hack in QuickHack.SystemCollapseLvl3Hack:BaseStatusEffect.SystemCollapse \
  QuickHack.SuicideHackBase:BaseStatusEffect.SuicideWithWeapon; do
  action=${hack%%:*}
  effect=${hack#*:}
  mark
  # NPCs to hack whatever the street holds.
  cmd npc spawn 2
  expect 'npc spawn: 2 gangers' 10
  pause 3 # settle: the gangers in the world before the join (no line shows it)
  # On the gangers (--hit-record: the newest of that record), not the street's
  # first NPC: a crowd civilian in fear took System Collapse four times and
  # never fell (2026-11-30), and has no weapon to turn on itself.
  peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode idle --hack-npcs 8 --hit-record Character.kab_tyger_claws_biker1_ranged1_saratoga_ma --hack-action "$action" --hack-effect "$effect"
  expect_peer "upload $action on npc [0-9]+" 30
  expect "hacks: player [0-9]+ uploads $action on npc [0-9]+" 15
  expect "hacks: player [0-9]+'s upload of $action on npc [0-9]+ done" 20
  expect "npcs: [0-9]+ gets $effect from player [0-9]+" 10
  # The real NPC's end, the host's word, heard by the guest.
  expect_peer 'npc [0-9]+ (died|knocked out)' 30
  shot "hacks-ultimate-${effect#BaseStatusEffect.}"
  pkill -x tandem-peer
  pause 3 # settle: the guest gone before the next join, and no hang after the last
done
reject 'combat: attack .* unknown here'
reject 'watchdog: game thread silent'
