# A guest whose host went (leave = stay wrote nothing) still owes the session's save: the pause menu's Exit makes it first, then quits to the desktop (dry: no save written, no exit made)
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-22 (sweep)
# The exit flow reads whether a save may be written: a test game locks its
# saves (saves = off); this one runs dry and a guest in a session saves
# nothing, so the lock is off here.
ensure join saves=on
# The game's own locks before the join, printed: a lock found after the
# leave that was there before is our world's, not the leave's.
cmd exit check
note "before the join: $(await 'exit: owes a save' 10 || echo 'no exit check line')"
host_world - --mode idle
expect 'in the session as player' 30
expect 'save: leave solo -> session' 20
# The host goes: our world comes back and saving unlocks, nothing written.
mark
pkill -x tandem-peer
expect 'session ended' 60
expect 'save: back from co-op: our own world is back, saving unlocked \(leave = stay\)' 40
cmd progress
expect 'saves: leave = stay, step solo, our lock false, .* owed true, exit none' 10
# Our own quests run again: one may call at once, and its call holds the
# save (the game's Quest lock) until it ends (exit-owed on c, 2026-12-22:
# Quest 2.5 s after the resume, a call with a choice up at the next test
# reset, gone 30 s later). Printed, then asked again each round, the call's
# choices answered: a lock that never lets go still fails.
cmd test choice
note "after the leave: $(await 'test choice: ' 5 || echo 'no test choice line')"
answer_choices 'exit: owes a save true, blocked by nothing' 60 exit check
mark
cmd exit desktop dry
expect 'exit: the desktop held: our V is saved first \(dry\)' 10
expect 'save: leave solo -> waiting' 10
expect 'save: back from co-op: dry: no save written, counted as written' 10
expect 'exit: dry: would go to the desktop now' 10
cmd progress
expect 'saves: leave = stay, step solo, .* owed false, exit none' 10
# Owed no more: the next Exit is the game's own.
cmd exit check
expect 'exit: owes a save false' 10
reject 'save: back from co-op: quick save asked'
reject 'watchdog: game thread silent'
