# As host: a story character (Judy: spawn priority Quest, no quest affiliation, no quest's mark) left 95 m behind beside a guest stays ours, pinned, while the ganger beside her is handed to the guest
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# Written from the rule (npcs::StoryNpc, 2026-12-13), not run in game: before
# it only a quest's mark pinned an NPC, and Judy went with the ganger, her
# brain off on the host's game.
ensure host
address=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
peer join "$address":27450 --name near --mode region --region-far 6 --region-walk-at -1 --region-npcs 0
expect 'regions: linked with player [2-9]' 30
cmd npc spawn 1 Character.Judy
expect 'npc spawn: 1 gangers' 10
cmd npc spawn 1
expect 'npc spawn: 1 gangers' 10
pause 3 # settle: both are announced on the next share rounds (no line names the announcement)
cmd npc list
expect 'npc list: [0-9]+ ours Character.Judy' 10
judy=$(since | grep -oE 'npc list: [0-9]+ ours Character.Judy' | tail -1 | grep -oE '[0-9]+' | head -1)
note "Judy is npc $judy"
# Our V goes 95 m off (beyond kKeep, 80 m, within kLose, 130 m); the guest
# stays where it stood, 6 m from them (within kTake, 55 m).
cmd where
expect 'where: [-0-9.]+ ' 5
read -r x y z < <(since | grep -oE 'where: [-0-9.]+ [-0-9.]+ [-0-9.]+' | tail -1 | awk '{ print $2, $3, $4 }')
far=$(awk -v x="$x" 'BEGIN { print x + 95 }')
cmd teleport "$far $y $z"
# The ganger is asked for and given; Judy never is.
expect 'regions: handover out: npc [0-9]+ to player [2-9], health' 20
cmd npc list
expect "npc list: $judy ours Character.Judy" 10
reject "regions: handover out: npc $judy to player"
reject 'watchdog: game thread silent'
