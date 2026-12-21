# As host: a line of the exception file that names no resource of this game is not applied and said (the fallback story exception stale), the shipped lines all resolve
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# Not run in game (written 2026-12-13, the game machine off).
# tandem.ini adds one line to exceptions.txt's: a quest phase no archive
# has. The first frame asks the game's resource depot for every path
# (plugin exceptions.cpp, ResolveExceptions): that one alone is stale. The
# fallback is counted at the start, before the test reset forgets the
# fallbacks: its log line is what stays.
allow_fallback "story exception stale"
ensure host 'exception=phase base/tandem/no_such_phase.questphase world'
expect 'exceptions: [0-9]+ entries \([0-9]+ from exceptions.txt, the rest from tandem.ini\)' 60
expect 'exceptions: [0-9]+ paths and [0-9]+ records asked of this game, 1 stale \(not applied\)' 60
expect 'degraded: fallback story exception stale' 10
reject 'exceptions: the resource depot knows none of the'
reject 'engine: quest routers is off'
reject 'watchdog: game thread silent'
