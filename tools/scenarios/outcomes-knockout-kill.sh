# A guest knocks the host's NPC out, then kills it where it lies: the death that follows the knock-out reaches the guest (npcs.md, "Outcomes")
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance a)
ensure host
# Earlier scenarios may have killed everyone around V: three gangers to share.
cmd npc spawn 3
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode idle --body female --hit-npcs 1 --strike knockout-kill
expect_peer 'hit npc [0-9]+ \(nonlethal\): 35 health, 0 poise, flags 0x14' 30
expect 'npcs: [0-9]+ knocked out \(by player ([2-9]|[1-9][0-9]+)\)' 60
expect_peer 'npc [0-9]+ knocked out \(by player ([2-9]|[1-9][0-9]+)\)' 10
# Its body, hit with lethal strikes: dead on the host, and on the guest.
expect_peer 'hit npc [0-9]+ \(plain\): 35 health' 10
expect 'npcs: [0-9]+ died \(killer: player ([2-9]|[1-9][0-9]+)\)' 20
expect_peer 'npc [0-9]+ died' 10
reject 'watchdog: game thread silent'
