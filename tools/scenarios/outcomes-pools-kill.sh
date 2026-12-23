# As host: our NPC killed by a strike whose striker has no body here (the guest's device): its pools only, no hit; the death a killing hit plays, on our body and told to every copy, and the corpse watch reads it (TandemReactionsSync.DiesUnhit; no `corpse pose` fallback, undeclared)
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-22 23:57 (instance c)
ensure host
# The mock's strikes name no attack record.
allow_fallback "record substituted"
# Earlier scenarios may have killed everyone around V: gangers to kill.
cmd npc spawn 3
expect 'npc spawn: [0-9]+ gangers ahead' 10
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode idle --body female --hit-npcs 1 --strike device
expect_peer 'hit npc [0-9]+ \(device\): 35 health, 0 poise, flags 0x800' 30
# The mock strikes the host's newest NPC: often a crowd car's driver,
# who dies in its seat (no ragdoll there: "dead in a vehicle seat", 20 s
# on). The first one killed on foot is the one checked, its corpse read.
expect 'corpse: npc [0-9]+ (at rest after|lies in its death animation)' 90
npc=$(since | grep -oE 'corpse: npc [0-9]+ (at rest after|lies in its death animation)' | head -1 | grep -oE 'npc [0-9]+' | grep -oE '[0-9]+')
expect "npcs: $npc died" 5
expect "outcomes: npc $npc struck by device 0 of player [0-9]+: .*\(no body of it here: the pools only\)" 5
expect "reaction: npc $npc plays death" 5
expect_peer "npc $npc reacts: type 7" 10
expect_peer "npc $npc died" 10
reject 'watchdog: game thread silent'
