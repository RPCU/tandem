# As host: a player whose NPCs walk into our region, of a rival gang, fights ours across the two games: our NPC's hit on a proxy of theirs is an NPC's strike to its owner, theirs on ours lands from our proxy of their NPC, no player's kill
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instance a)
# Written 2026-12-15 (combat.md, "Hits between NPCs"): not run.
# The handed-over NPC may need the respawn of regions.md §4.
allow_fallback "proxy respawned"
ensure host
# Two Tyger Claws of our own, theirs 6th Street: no friends of each other.
cmd npc spawn 2
expect 'npc spawn: 2 gangers' 10
address=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
peer join "$address":27450 --name far --mode region --region-far 400 --region-walk-at 10 --region-speed 20 --region-npcs 3 --region-record Character.rcr_sixthstreet_hooligan_melee1_knife_wa --region-npc-strike 45
expect 'in the session as player|joined \(player' 30
expect 'regions: linked with player [2-9]' 40
expect 'puppet [0-9]{8,}: controller handed to the engine' 30
cmd npc count
# Its 3, and any of ours its V's region took over on the way (a proxy 32
# besides them, 2026-12-20).
expect 'npcs shared: [0-9]+, .*ours [1-9][0-9]*, proxies ([3-9]|[1-9][0-9])'
# Our ganger's hit on one of theirs: an NPC's strike, to their game.
cmd npc punch 30 by npc
expect 'npc punch: [0-9]+ .* by our npc [0-9]+' 10
expect_peer 'region: npc [0-9]+ of player 1 struck our npc [0-9]{8,}: [0-9]+ damage' 10
# Their ganger's on ours: made from our proxy of it, no player's hit.
expect_peer 'region: our npc [0-9]{8,} struck npc [0-9]+: 30 damage \(--region-npc-strike\)' 60
expect 'outcomes: npc [0-9]+ struck by npc [0-9]{8,} of player [2-9]: [0-9.]+ health' 10
reject 'outcomes: npc [0-9]+ struck by npc [0-9]+ of player [0-9]+: .*no body of it here'
reject 'npc punch: no NPC of ours to strike with'
reject 'watchdog: game thread silent'
