# The host loads a save beside a partner's NPCs, one wounded, one at a car's wheel, one dead: after the load each is shown again as its owner has it, the wounded one at its health, the driver in its seat, the body where it lay, emptied
# shellcheck shell=bash disable=SC2317,SC2154
# session.md, "A save loaded inside the session": the new scripts show none
# of the old world's proxies; before, they came back from the session's
# record alone after 2 s, at full health and on foot in the road.
allow_fallback "proxy respawned"
ensure host
address=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
peer join "$address":27450 --name far --mode region --region-far 12 --region-npcs 3 --region-cars 1 --region-driver --region-kill-at 8
expect 'joined \(player [0-9]+' 30
expect 'npcs: proxy [0-9]{8,} seated in seat_front_left of player [0-9]+.s vehicle' 60
expect 'npcs: proxy [0-9]{8,} died' 30
dead=$(since | grep -oE 'npcs: proxy [0-9]{8,} died' | tail -1 | grep -oE '[0-9]{8,}')
cmd npc punch 40
expect 'combat: hit on proxy [0-9]{8,} for [0-9.]+' 10
npc=$(since | grep -oE 'combat: hit on proxy [0-9]{8,}' | tail -1 | grep -oE '[0-9]{8,}')
expect_peer "region: player 1 hit our npc $npc: [0-9]+ damage, health 0\\.[0-9]+" 10
# (Wounded here too before the load, or whole against whole would pass.)
await_value hurt '<' 100 10 npc "$npc" health
note "npc $npc is at $hurt here before the load"
mark
cmd test reload
expect 'test reload: loading our last save' 10
expect 'session: a world loaded inside the session' 120
expect 'npcs: proxy [0-9]{8,} seated in seat_front_left of player [0-9]+.s vehicle' 60
await_value again = "$hurt" 30 npc "$npc" health
# The body: no record lists it, its owner said it once.
expect "npcs: proxy $dead lay dead before our load: shown again" 10
expect "npcs: proxy $dead's body came after its death: it dies now" 60
expect 'loot: a body our V may have looted already, .* is shown empty' 10
# Parted by the load, a new link tells everything anyway: the path is not tested.
reject 'regions: linked with nobody'
reject 'session: starting as host'
reject 'watchdog: game thread silent'
