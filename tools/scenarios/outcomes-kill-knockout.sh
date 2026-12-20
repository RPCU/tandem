# As a guest: our lethal blow on the host's NPC, which its owner calls a knock-out (a lethal blow on one that can be defeated): the proxy never dies here, it goes down unconscious at its owner's word (npcs.md, "Outcomes")
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance c)
ensure join
# The mock host stands 20 m off with one NPC of its own, which a lethal
# blow knocks out.
peer host --mode region --region-far 20 --region-walk-at -1 --region-npcs 1 --region-knockout
expect 'in the session as player' 30
expect 'regions: linked with player 1' 30
expect_peer 'region: running 1 NPC\(s\) of our own' 30
npc=$(grep -oE 'ids from [0-9]+' "$peer_log" | tail -1 | grep -oE '[0-9]+$')
await_value shown = up 20 npc "$npc" outcome
# An instant kill: a knock-out on its owner's game, never a death here.
cmd npc punch
expect "combat: instant kill on proxy $npc, for the host" 10
expect_peer "region: our npc $npc knocked out \(by player [0-9]+\)" 10
expect "npcs: proxy $npc knocked out, by us" 10
await_value shown = down 10 npc "$npc" outcome
pause 3 # settle: down at its owner's word, it stays down
reject "npcs: proxy $npc died"
reject "npcs: proxy $npc .*: a new body"
query shown npc "$npc" outcome
expect_value "$shown" = down
reject_peer "region: our npc $npc died"
reject 'watchdog: game thread silent'
