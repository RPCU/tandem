# As a guest: our kill of the host's NPC shown first, its owner calls it a knock-out (a lethal blow on one that can be defeated): a new body lies unconscious where it fell, never standing (npcs.md, "Outcomes")
# shellcheck shell=bash disable=SC2317,SC2154
ensure join
# The mock host stands 20 m off with one NPC of its own, which a lethal
# blow knocks out.
peer host --mode region --region-far 20 --region-walk-at -1 --region-npcs 1 --region-knockout
expect 'in the session as player' 30
expect 'regions: linked with player 1' 30
expect_peer 'region: running 1 NPC\(s\) of our own' 30
npc=$(grep -oE 'ids from [0-9]+' "$peer_log" | tail -1 | grep -oE '[0-9]+$')
await_value shown = up 20 npc "$npc" outcome
# An instant kill: shown here at once, a knock-out on its owner's game.
cmd npc punch
expect "npcs: proxy $npc died by our hit \(ahead of the host\)" 10
expect_peer "region: our npc $npc knocked out \(by player [0-9]+\)" 10
expect "npcs: proxy $npc knocked out on its owner.s game \(our kill shown first\): a new body, lying unconscious" 10
await_value shown = down 10 npc "$npc" outcome
pause 3 # settle: past the 1.5 s a kill shown first waits, never brought back standing
reject 'npcs: proxy [0-9]+ lives on the host'
reject "npcs: proxy $npc .*: a new body, standing"
query shown npc "$npc" outcome
expect_value "$shown" = down
reject_peer "region: our npc $npc died"
reject 'watchdog: game thread silent'
