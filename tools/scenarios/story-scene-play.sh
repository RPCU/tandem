# Two games, §13.180's in-game tests 1-3: a vanilla scene started by the scene system's own entry (CreateSceneInstance, requests 1 and 2) under an owner of ours plays, a second create with that owner is refused, request 6 ends it; its actors' plans and entities are logged by the dispatcher hook; on a frozen guest, whether its quest nodes reach the freeze
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# research/engine/story.md §13.180, "To settle in game". Off by default
# (scene_test). The scene: q101_07c_johnny_triggers (tier 3, Johnny and two
# third-person Vs spawned by the scene, the player found in context).
scene='base\quest\main_quests\part1\q101\scenes\q101_07c_johnny_triggers.scene'
# Its wheelchair is a workspot the partner's puppet of our V cannot take.
allow_fallback "workspot not entered"
ensure host scene_test=on
PARTNER_KEYS=scene_test=on
partner_join
mark
# Test 3 first: the dispatcher hook logs each actor.
cmd story scene play cast on
expect 'scene play: cast log on' 5
# Test 1: it starts, and plays.
cmd story scene play "$scene" johnny_triggers
expect 'scene play: playing .*q101_07c_johnny_triggers.scene as \{scene 0x[0-9a-f]+, owner 0x74616e64' 15
expect 'scene play: cast actor [0-9]+ plan 1 .*: acquired' 10
expect 'scene play: bind actor [0-9]+ \(plan 1\) .*: entity 0x1\b' 10
await_report 8 'scene play: state: our V in a scene' story scene play state
# The same resource and owner again: refused.
cmd story scene play again
expect 'scene play: refused' 5
# Test 2: on the partner, frozen under our story, the same scene: whether
# its quest nodes go through the freeze (refused there) or past it.
pmark
pcmd story scene play fact q101_done
expect_partner 'scene play: fact q101_done = ' 12
pcmd story scene play "$scene" johnny_triggers
expect_partner 'scene play: (playing|refused)' 15
pause 8 # settle: the scene plays a while, its nodes reaching the freeze, before the counts are read again (from the log: no query to await)
pcmd story scene play fact q101_done
pause 2 # settle: the second count in before the stop (expect_partner cannot tell it from the first)
pcmd story scene play stop
# The freeze's counts went up while it played: its nodes reach the freeze.
refused() { psince | grep -E 'scene play: fact' | sed -n "$1p" | sed -E 's/.*: ([0-9]+) nodes refused.*/\1/'; }
before=$(refused 1)
after=$(refused 2)
expect_changed "$before" "$after" up
# Request 6 (the cleanup's, after a scene finished) does not end one that
# runs (2026-11-28: our V still in it 14 s later; §13.180, "Run in game").
# Said, not asserted either way: what stops a running scene is not found.
cmd story scene play stop
# The scene's own clock pause (q101_player) is given back by the stop
# (research time.md §13.442): the world runs, the next reset is not refused.
await_value world = running 5 world
pause 4 # settle: what is noted is our V 4 s after the stop request (in the scene still, or not)
cmd story scene play state
pause 1 # settle: the state's answer in before the note (an earlier one would match a wait)
note "after request 6: $(since | grep -E 'scene play: state' | tail -1 | sed 's/.*scene play: state: //' | cut -d';' -f1)"
note "$(since | grep -E 'scene play: (cast|bind) ' | sed 's/.*scene play: //' | head -12 | tr '\n' '|')"
cmd story scene play cast off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
