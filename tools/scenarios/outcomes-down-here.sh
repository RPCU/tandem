# As a guest: the host's NPC put down on our game alone (an effect that ran here, no word to its owner): 5 s on, a new body stands, as its owner's NPC does (npcs.md, "Outcomes")
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance c)
ensure join
# The mock host stands 20 m off with one NPC of its own, which nothing hits.
peer host --mode region --region-far 20 --region-walk-at -1 --region-npcs 1
expect 'in the session as player' 30
expect 'regions: linked with player 1' 30
expect_peer 'region: running 1 NPC\(s\) of our own' 30
npc=$(grep -oE 'ids from [0-9]+' "$peer_log" | tail -1 | grep -oE '[0-9]+$')
await_value shown = up 20 npc "$npc" outcome
pause 3 # settle: the proxy's body ready (its controller 2 s after it loads)
cmd npc down here
expect "npc down here: proxy $npc" 10
await_value shown = down 5 npc "$npc" outcome
pause 2 # settle: still within kDownAlone (5 s)
reject "npcs: proxy $npc down here"
expect "npcs: proxy $npc down here \(down\) with no word of it in 5 s, standing on its owner.s game: a new body, standing" 10
await_value shown = up 15 npc "$npc" outcome
# Nothing of it reached its owner: its NPC stood throughout.
reject_peer "npc $npc gets effect"
reject_peer "region: .*npc $npc (died|knocked out|lies defeated)"
reject 'watchdog: game thread silent'
