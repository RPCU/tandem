# As host: a guest's hits make our NPCs react, and each reaction they play (and their death) is sent to the guests
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-22 (sweep)
ensure host
# Earlier scenarios may have killed everyone around V: three gangers to hit.
cmd npc spawn 3
# --hit-record: the gangers. The newest NPCs are the street's otherwise:
# drivers seated in the cars near the guest's V, which die in their seat with
# no reaction sent (2.51 sweep, 2026-12-14: four drivers struck first).
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode idle --hit-npcs 1 --hit-record Character.kab_tyger_claws_biker1_ranged1_saratoga_ma
expect 'joined \(player [0-9]+' 20
expect_peer 'hit npc [0-9]+ \(plain\): 35 health' 30
expect 'outcomes: [0-9]+ struck by player [0-9]+' 15
# The first twitch is said (the count starts again at test reset), its death
# always: a ganger takes about 15 hits of 35 at two players' health.
expect 'reaction: npc [0-9]+ plays (twitch|impact|stagger|pain|knockdown|ragdoll|death) \(sent to the games linked with us' 20
expect 'npcs: [0-9]+ died' 60
expect 'reaction: npc [0-9]+ plays (death|ragdoll) \(sent to the games linked with us' 20
expect_peer 'npc [0-9]+ reacts: type [2-7]' 20
reject 'watchdog: game thread silent'
