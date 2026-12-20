# As a guest: the host's NPC netrunner's trace runs to its end on our V: our game ends it as alone, and the squad part (its squadmates set on us) goes to the NPC's owner
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-11-22 (sweep)
# V must stand still out of combat for the trace to run its course.
ensure join
host_world recordings/npcs.rec --mode idle --body male --hack-player 120
expect 'in the session as player' 30
expect 'puppet 6[0-9]{4}: controller handed to the engine' 30
expect_peer 'npc [0-9]+ hacks player [0-9]+ with AIQuickHack.HackRevealPosition' 25
expect 'hacks: npc [0-9]+ hacks our V with AIQuickHack.HackRevealPosition \(trace\)' 10
# The trace's upload runs on our V (its pool fills): it stopped at its first
# tick while the trace's start was unset (LastPlayerHackPosition).
pause 3 # settle: past its first tick, where it once stopped (read before it, a stop looks like a rise)
query early upload
await_changed later "$early" up 13 upload
expect 'hacks: npc [0-9]+.s trace of our V ran to its end: its owner sets its squad on us' 60
reject 'hacks: npc [0-9]+.s trace of our V stops at'
expect_peer "npc [0-9]+'s trace of player [0-9]+ ran to its end: its squad is set on them" 10
# ...and its hack action ends there (HackDone: the game's HackingCompleted signal).
expect_peer "npc [0-9]+'s hack on player [0-9]+ ran to its end: its hack action ends" 10
query after upload
expect_value "$after" = none
reject 'watchdog: game thread silent'
