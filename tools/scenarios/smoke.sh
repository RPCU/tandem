# The game loads as host, plays, answers commands, and stays up
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-22 (sweep)
# touches: all (a canary: re-run after any change to the game-facing build, tools/scenario-inputs.py)
ensure host
cmd where
expect 'where: '
pause 10 # settle: 10 s of play, in which no error and no silent game thread may come
reject '\[error|watchdog: game thread silent'
