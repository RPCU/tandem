# Another player in a breach (a minigame whose game stands still): its puppet is held where it stood and idles with a tablet from the game's files, then is free again
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance a)
ensure host
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male --activity minigame --activity-at 6 --activity-for 15
expect 'joined \(player [0-9]+' 20
expect 'player [0-9]+: busy 4 \(flags 0x5' 20
expect 'activities: player [0-9]+ is busy in a minigame' 5
# The tablet's idle (core activity::kIdleTabletWorkspot), authored for the puppet's rig.
expect "poses: player [0-9]+'s workspot 2737696118300371181: " 10
cmd busy report
expect 'held true' 5
expect 'activities: player [0-9]+ is busy nothing \(was in a minigame\)' 25
await_report 8 'activities: ours nothing.*0 busy puppet' busy report
reject 'could not enter workspot 2737696118300371181'
reject 'left workspot 2737696118300371181 at once'
