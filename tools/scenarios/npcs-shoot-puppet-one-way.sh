# As host: an NPC hostile to the mock guest's puppet while the puppet is not hostile back (its V's attitude, neutral) still lets its shots at it land
# shellcheck shell=bash disable=SC2317
# npcs-shoot-puppet 2026-12-21: the mock joined 0.2 s after the spawn, only the reports turned the NPC on the puppet, one way, and none of 154 shots might land (each shot aimed to miss is said at debug: which gate, what it read)
ensure host
cmd god on
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
expect 'joined \(player [0-9]+' 20
cmd npc hostile puppets one way
expect 'npc hostile: now hostile \(attitude groups: .*player [0-9]+ ' 20
expect "shots: npc [0-9]+'s shots at player [0-9]+ are fired and decided on their game" 40
expect_peer 'npc [0-9]+ fires at us \(weapon 0x[0-9a-f]+, speed [0-9.]+, may land\)' 30
pause 10 # settle: the NPC fires at the puppet a while, the game thread alive
cmd npc hostile clear
cmd god off
reject 'watchdog: game thread silent'
