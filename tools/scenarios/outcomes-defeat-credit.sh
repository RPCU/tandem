# As a guest: the host's NPC lies defeated by our hit, its owner says (NpcDefeat): our game pays the defeat as the game pays its own, once (npcs.md, "Outcomes")
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance c)
ensure join
# The mock host stands 20 m off with one NPC of its own: it lies defeated
# 20 s in, by the hit of player 2 (us, its first guest).
peer host --mode region --region-far 20 --region-walk-at -1 --region-npcs 1 --region-defeat-at 20 --region-defeat-by 2
expect 'in the session as player 2 ' 30
expect 'regions: linked with player 1' 30
expect_peer 'region: running 1 NPC\(s\) of our own' 30
npc=$(grep -oE 'ids from [0-9]+' "$peer_log" | tail -1 | grep -oE '[0-9]+$')
await_value shown = up 20 npc "$npc" outcome
expect_peer "region: our npc $npc defeated by player 2 \(--region-defeat-by\)" 30
expect "npcs: proxy $npc lies defeated, as on its owner.s game" 10
expect "npcs: proxy $npc defeated by us: paid as the game pays its own" 10
reject "npcs: proxy $npc defeated by player [0-9]+: our assist paid"
reject 'watchdog: game thread silent'
