# As a guest: the host's NPC throws a knife at our V (Kurt Hansen's, ThrowableKnifeNPC): it flies from our proxy's hand, stops where the real one stuck, goes with it, and hurts nobody here
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instance c)
# combat-coverage.md ("Thrown knives, launchers": `Throw` Knife with
# kThrowByNpc, the thrower in `npc`). Needs PR #804's Throws.reds (the NPC
# knife's launch from the proxy, which logs "throws: npc N's knife M (…)
# launched from its proxy"; without it no copy flies, and none ends here).
# The mock host's --npc throws
# Items.Kurt_Knife_NPC at our V every 8 s (20 m/s), stuck at our feet, gone
# 5 s later.
# The copy goes first, 3 s after it stuck (an NPC's knife's lifetime,
# projectile.npc_throwable_knife_params.lifetime): its end (2) is then its
# own release ("ended here (2): released at its own time").
# To look at: the knife leaving the proxy's left hand toward V, stopping at
# its feet, then gone; no hit on V (the host's word alone hurts it).
ensure join
query before health
peer host --mode idle --body female --npc Character.kab_tyger_claws_biker1_ranged1_saratoga_ma \
  --throw 8 --throw-kind knife --throw-by-npc
expect 'in the session as player' 30
expect_peer 'npc [0-9]+ throws knife [0-9]+ \(Items\.Kurt_Knife_NPC\) at player [0-9]+' 30
expect_peer 'our knife [0-9]+ sticks' 5
expect "throws: player [0-9]+'s throw [0-9]+ ended here \\(1\\)" 10
shot combat-throw-npc-knife
expect_peer 'our knife [0-9]+ picked up again' 10
expect "throws: player [0-9]+'s throw [0-9]+ ended here \\(2\\)" 10
reject 'outcomes: [0-9]+ struck by player'
# The copy hurt nobody: our health is where it was.
query after health
expect_changed "$before" "$after" same
reject 'watchdog: game thread silent'
