# As a guest whose world was loaded from a save: the game says it has a checkpoint of this playthrough, what the trip home loads
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-20 (sweep, instance c)
# docs/architecture/progression.md, "The trip home", step 1. A world loaded
# for the join counts as our own save on disk only when the game has a
# checkpoint of its playthrough (`HasLastCheckpoint`, the death menu's own
# test before `LoadLastCheckpoint(true)`; progress::OwnSaveOnDisk): read
# offline from the game's scripts, never seen in game. This settles the
# loaded half: after a save's load it must answer true, or every join by a
# load would lose the host's world. The other half is by hand (a test game
# never saves, and starts no new game): Co-op, Join a game, Create a new V
# on an install with saves of another V: `story world` must say false, the
# session `home: no save of our own world before this session`, and the
# leave must keep the new V in place, free to save.
ensure join host_world=on
mark
cmd story world
expect 'world: enabled .* a checkpoint of this playthrough true' 10
