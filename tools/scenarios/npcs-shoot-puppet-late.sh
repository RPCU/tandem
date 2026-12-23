# As host: an NPC made hostile to the puppets before the mock guest joins, the late puppet left to its reports (npcs-shoot-puppet's order on 2026-12-21), still lets its shots at the puppet land
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-22, three runs (instance a)
# npcs-shoot-puppet 2026-12-21: the mock joined 0.17 s after the NPC was set up, only the reports turned it on the puppet, and none of 154 shots might land, the NPC seeing and targeting it; each shot aimed to miss now says at debug its gate and what the gates read (the attitudes both ways among them)
ensure host
cmd god on
cmd npc hostile puppets late
expect 'npc hostile: now hostile \(attitude groups: npc [^,]*, V [^,)]*\)' 20
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
expect 'joined \(player [0-9]+' 20
expect "shots: npc [0-9]+'s shots at player [0-9]+ are fired and decided on their game" 40
expect_peer 'npc [0-9]+ fires at us \(weapon 0x[0-9a-f]+, speed [0-9.]+, may land\)' 30
pause 10 # settle: the NPC fires at the puppet a while, the game thread alive
cmd npc hostile clear
cmd god off
reject 'watchdog: game thread silent'
