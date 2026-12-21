# A guest's save in its own world (host_world off), asked as the quick save key asks it: a checkpoint, the leave steps, the save (dry: counted as written), then the same session joined again
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# docs/architecture/progression.md, "A guest's save in a session". Without
# the host's world a guest's world is its own, held: the save puts it back
# first (the leave steps), as saves-checkpoint, then joins again. Runs dry
# (`cmd save dry`): a guest in a session writes no save here.
ensure join saves=on
host_world - --mode idle
expect 'in the session as player' 30
expect 'save: leave solo -> session' 20
pause 3 # settle: the join's own save steps logged before the mark
mark
cmd save dry
expect 'save: asked as a guest: checkpoint' 10
expect 'checkpoint: leaving to save our V, then joining again \(dry\)' 10
expect 'coop notice: Co-op checkpoint: saving your V' 10
expect 'save: leave session -> cleaning' 10
expect 'save: back from co-op: our own world is back, saving unlocked \(leave = stay, a save wanted\)' 30
expect 'save: back from co-op: dry: no save written, counted as written' 20
expect 'checkpoint: saved: joining the session again' 10
expect 'in the session as player' 30
expect 'save: leave solo -> session' 20
reject 'save: back from co-op: quick save asked'
reject 'save: asked as a guest: character'
reject 'checkpoint: the session could not be chosen again'
reject 'watchdog: game thread silent'
