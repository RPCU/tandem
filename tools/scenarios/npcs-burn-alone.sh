# Alone, no session: an enemy's incendiary grenade sets our V on fire: what the fire takes by the game's own rules, to hold npcs-burn-guest's guest against (a measure)
# shellcheck shell=bash disable=SC2317,SC2154
ensure off
cmd npc hostile clear
# Neutral to our V: its own shots take nothing.
cmd npc hostile puppets
expect 'npc hostile: .* spawning \(true\)' 10
pause 3 # settle: the ganger's body spawned
cmd god heal
expect 'god heal: health full' 10
query before health points
mark
cmd npc hostile burn
expect 'npc hostile burn: .* sets our V on fire' 5
# (The first tick is in already; the test's blast itself takes nothing here.)
query blast health
pause 10 # settle: time-based: the fire's ticks, over in 7 s
query burnt health low
happened 1 'fire on our V alone'
expect_value "$burnt" '<' "$blast"
note "alone: health $before points, $blast % after the blast, $burnt % at the lowest while it burnt: the fire took $(awk -v a="$blast" -v b="$burnt" 'BEGIN { printf "%.1f", a - b }') % (2026-12-27, a V of 257 points: 14 ticks of 4.07 %, 57 % from full, alone and as a guest alike)"
cmd npc hostile clear
reject 'watchdog: game thread silent'
