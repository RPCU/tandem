# As a guest: the host's NPC lies defeated, alive (NpcHealth kNpcDefeated): our proxy lies limp with it, never brought back meanwhile, and stands again as a new body when it gets up (npcs.md, "Outcomes")
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance c)
ensure join
# The mock host stands 20 m off with one NPC of its own: it lies defeated
# 20 s in and gets up 35 s in.
peer host --mode region --region-far 20 --region-walk-at -1 --region-npcs 1 --region-defeat-at 20 --region-up-at 35
expect 'in the session as player' 30
expect 'regions: linked with player 1' 30
expect_peer 'region: running 1 NPC\(s\) of our own' 30
npc=$(grep -oE 'ids from [0-9]+' "$peer_log" | tail -1 | grep -oE '[0-9]+$')
await_value shown = up 20 npc "$npc" outcome
expect_peer "region: our npc $npc lies defeated" 30
expect "npcs: proxy $npc lies defeated, as on its owner.s game" 10
await_value shown = down 5 npc "$npc" outcome
pause 5 # settle: past kDownAlone (5 s), limp with its owner's defeat, no new body
reject "npcs: proxy $npc .*: a new body"
expect_peer "region: our npc $npc got up" 20
expect "npcs: proxy $npc got up on its owner.s game: a new body, standing" 10
await_value shown = up 15 npc "$npc" outcome
reject 'watchdog: game thread silent'
