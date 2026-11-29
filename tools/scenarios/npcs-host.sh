# The host shares its NPCs: a joining player records spawns and states
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-22 (sweep)
ensure host
# NPCs to share whatever the street holds (rain and night empty it).
cmd npc spawn 3
expect 'npc spawn: 3 gangers' 10
pause 3 # settle: the gangers in the world before the join (no line shows it)
mkdir -p recordings
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode idle --record recordings/npcs.rec
expect_peer 'in the session' 20
expect_peer 'recorded the spawn of npc [0-9]+' 20
pause 20 # settle: 20 s of NPC traffic recorded (recordings/npcs.rec, which other scenarios play)
cmd npc count
expect 'npcs shared: [1-9]'
expect_peer 'recorded [1-9][0-9]* NPC messages' 20
