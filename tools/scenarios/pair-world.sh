# Two games: the time of day, the weather, the rain, the wet ground and the city's lights are the host's on both, at the join and after a time skip
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# needs two games
# parity.md rows 17-19, world.md: each game's own systems read (its parity
# dump's world line) and compared, not a log line of ours.
# To look at: the same sky, light and wet streets on both screens
# (pair-world-join, pair-world-skip).
ensure host
# V's flat: a time skip there is the wheel's (skip-wheel).
from=$(settled_lines)
cmd teleport home
await_settled ours "$from" -915 1879.5 36.3 34 >/dev/null || fail "our V did not settle at home within 34 s"
partner_join
# A guest blends to the host's weather over 10 s; its clock is set back when
# more than 60 game seconds off (World.reds).
pause 15 # settle: the partner blends to our weather over 10 s, its clock set back (no line says the blend is over)
compare world
shotpair pair-world-join
# The clocks follow, not only meet once: compared twice more 15 s apart
# (a host's time set as it came after the partner's loading screen left
# its clock 63 game s behind, round 193825).
for _ in 1 2; do
  pause 15 # settle: one more World of ours (every 10 s) heard and followed
  compare world
done
# The game's own 0.05 slow motion as the partner's join's loading screen
# ends (its HUD hidden, 3 s) is its alone: neither a mod's nor a bubble
# (taken for both on every join, 2026-12-22).
reject_partner 'time: a slow motion of no reason we know'
reject 'time: player [0-9]+ abilities 4'
# A skip of ours, asked of the partner, taken there: both clocks 3 h on, the
# same weather after.
mark
pmark
cmd skip ask 3
expect 'activities: asked to skip [0-9]+ -> [0-9]+ s \(reason 0\)' 5
expect_partner 'activities: player 1 asks to skip [0-9]+ -> [0-9]+ s' 10
pcmd skip accept
expect_partner 'activities: time skip [0-9]+ of player 1 accepted' 5
expect 'activities: time skip [0-9]+ of player 1 ended: applied' 15
expect 'activities: our clock moved by 10800 s' 5
expect_partner 'activities: time skip [0-9]+ of player 1 ended: applied' 15
# Our game thread waits out its skip's loading screen (13 s, 2026-11-29)
# before its next World says the new weather; the partner blends to it.
pause 30 # settle: our skip's loading screen, then the next World's weather and the partner's 10 s blend to it (no line says the blend is over)
compare world
shotpair pair-world-skip
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
