# The game loads as host, plays, answers commands, and stays up
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-22 (sweep)
ensure host
cmd where
expect 'where: '
pause 10
reject '\[error|watchdog: game thread silent'
