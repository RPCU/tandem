# As host: Phantom Liberty's point of no return is a scene's own checkpoint: the scene node hook reads a playing scene's quest nodes, and our point of no return reaches the guest
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# research story.md §13.405, §13.389. q307's checkpoint (q307_01_pickup.scene
# node 617) follows two choices and two journal nodes from every entry
# point: not played here. A scene the scene test starts runs its own quest
# nodes through the hook (q101_07c_johnny_triggers: a world data node one
# step from its entry); `story noreturn checkpoint` stands in for the flag.
scene='base\quest\main_quests\part1\q101\scenes\q101_07c_johnny_triggers.scene'
ensure host scene_test=on
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male
expect 'joined \(player [0-9]+' 20
await_report 5 'story: scene quest nodes seen [0-9]+ \(scene node hook on\)' story noreturn scenes
seen() { since | grep -E 'story: scene quest nodes seen' | tail -1 | sed -E 's/.*seen ([0-9]+).*/\1/'; }
before=$(seen)
cmd story scene play "$scene" johnny_triggers
expect 'scene play: playing .*q101_07c_johnny_triggers.scene' 15
pause 5 # settle: the scene runs its first quest nodes before the count is read again (from the log: no query to await)
cmd story noreturn scenes
pause 1 # settle: the second count in the log before it is read (an earlier one would match a wait)
after=$(seen)
expect_changed "$before" "$after" up
cmd story scene play stop
# The stopped scene lets the world run again and our V go: twice the next
# scenario's reset found the world paused and V in a background scene
# (hostworld-locker, arms-guest, 2026-12-21). A test clears what it adds.
await_value world = running 15 world
cmd story noreturn checkpoint
expect 'story: our point of no return, by its checkpoint' 5
expect_peer 'story: the host passed a point of no return \(by its checkpoint\)' 10
reject 'watchdog: game thread silent'
