# As the host with level_gap = 5, a level 1 guest: the session's level is the weaker V's plus 5, not the mean; with the gap off it is the mean, at once
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-11-29 (sweep)
# progression.md, "The level gap" (a host's rule, Rules.levelGap): the
# session's level as the host's game works it out and as the guest hears it.
ensure host level_gap=5
cmd npc spawn 3
expect 'npc spawn: 3 gangers' 10
pause 3
expect 'levels: our V is level [0-9]+' 20
ours=$(since | sed -nE 's/.*levels: our V is level ([0-9]+).*/\1/p' | tail -1)
# The mean of 1 and ours must be above 1 + 5 for the cap to show: level 14.
[ "${ours:-0}" -ge 14 ] || fail "our V is level ${ours:-?}: a gap of 5 shows from level 14 (the save's V)"
note "our V is level $ours"
peer join "$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')":27450 --mode front --body male --level 1
expect 'joined \(player [0-9]+' 20
expect_peer 'our V is level 1' 10
# Capped: 1 + 5.
expect "levels: the session's level is 6 \(2 players" 20
expect_peer "the session's level is 6 \(2 players\)" 10
cmd progress
expect 'levels: ours [0-9]+, session 6 \(2 players\)' 10
expect_peer 'npc [0-9]+ is level [0-9.]+' 20
# The host turns the gap off: the plain mean, on both games at once.
mark
cmd coop set level_gap off
expect 'coop: setting level_gap (changed|= off)' 5
expect "levels: the session's level is ([7-9]|[1-9][0-9]+) \(2 players" 20
expect_peer "the session's level is ([7-9]|[1-9][0-9]+) \(2 players\)" 10
cmd progress
expect 'levels: ours [0-9]+, session ([7-9]|[1-9][0-9]+) \(2 players\)' 10
# Back as this group's tandem.ini has it.
cmd coop set level_gap 5
expect 'coop: setting level_gap (changed|= 5)' 5
reject 'watchdog: game thread silent'
