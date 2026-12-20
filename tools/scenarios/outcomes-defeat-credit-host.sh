# As host: our NPC lies defeated by a guest's hit: who did it is said to the guest (NpcDefeat), our own hits on it paid as an assist (npcs.md, "Outcomes")
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instance a)
ensure host
# Earlier scenarios may have killed everyone around V: a ganger to defeat.
cmd npc spawn 1
expect 'npc spawn: 1 gangers ahead' 10
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode idle --body female
expect_peer 'in the session' 20
pause 3 # settle: the ganger shared with the guest
# As by the hit of player 2 (the mock, our first guest).
cmd npc defeat by 2
expect 'npc defeat: npc [0-9]+ lies defeated' 10
npc=$(since | grep -oE 'npc defeat: npc [0-9]+' | tail -1 | grep -oE '[0-9]+$')
expect "npcs: $npc lies defeated \(by player 2\)" 10
expect "npcs: $npc.s defeat is player 2.s: said, our assist paid" 5
expect_peer "npc $npc defeated by player 2, its owner says" 10
cmd npc defeat off
expect "npcs: $npc is no longer defeated" 15
reject "npcs: $npc (died|knocked out)"
reject 'watchdog: game thread silent'
