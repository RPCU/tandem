# A guest takes down the host's NPCs: the host's NPC spreads no blood pool (vanilla's DefeatTarget, played on the owner for the guest's takedown) and its death says so (NpcGone kGoneNoPool), so no copy spreads one either
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance a)
ensure host
cmd npc spawn 3
expect 'npc spawn: 3 gangers' 10
pause 3 # settle: the gangers in the world before the join (no line shows it)
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --grab-npcs 10 --carry-npcs 10
expect_peer 'grab npc [0-9]+' 40
expect 'takedowns: [0-9]+ taken down by player [0-9]+ \((kill|setUnconscious)\)' 60
# Killed by the takedown, or knocked out and killed by the throw: no pool
# either way (the takedown turned it off).
expect 'npcs: [0-9]+ died \(killer: player ([2-9]|[1-9][0-9]+)\); no blood pool' 40
shot takedown-pool
reject 'watchdog: game thread silent'
