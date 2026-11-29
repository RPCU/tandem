# A player joins in front of V: puppet spawned, dressed, moving, posed
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-22 (sweep)
# touches: all (a canary: re-run after any change to the game-facing build, tools/scenario-inputs.py)
ensure host
# A real V walking the streets (recordings/play/street.tplay), else one in front of ours.
play street --mode front --body female
expect 'joined \(player [0-9]+' 20
expect 'controller handed to the engine' 20
expect 'look of [0-9]+ keys' 20
expect 'player [0-9]+: [0-9]+ states, 0 dropped' 20
expect 'pose stream: player [0-9]+ drawn' 20
expect_peer 'look from player 1'
pause 5 # settle: 5 s of the puppet drawn, in which the game thread must not go silent
reject 'watchdog: game thread silent'
