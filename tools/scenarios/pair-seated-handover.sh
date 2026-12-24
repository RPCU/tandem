# Two games at V's building: a co-op time skip hands the host's seated passers-by to the partner in place; each stays seated in the game's own workspot on the host, never jumped out of it, never left standing
# shellcheck shell=bash disable=SC2317
# needs two games
# ride 27 (host a, 2026-12-23 21:43:22): the time skip's rebuild passed
# npcs 92 to 115 to player 2 in place; proxy 92, the host's own body seated
# in the game's own workspot (no TandemWorkspot component), was jumped to
# its owner's entry 8 there, out 0.03 s later and left standing beside its
# bench ("workspot not entered"). Now a body in the game's own spot is never
# jumped (TandemSpot.own); one the game lets go follows its owner.
# To look at: the passers-by seated in V's building's hall on both screens
# after the skip.
ensure host
from=$(settled_lines)
cmd teleport home
await_settled ours "$from" -915 1879.5 36.3 34 >/dev/null || fail "our V did not settle at home within 34 s"
partner_join
pause 15 # settle: the hall's passers-by shared and the partner's copies seated
mark
pmark
cmd skip ask 3
expect 'activities: asked to skip [0-9]+ -> [0-9]+ s \(reason 0\)' 5
expect_partner 'activities: player 1 asks to skip [0-9]+ -> [0-9]+ s' 10
pcmd skip accept
expect 'activities: time skip [0-9]+ of player 1 ended: applied' 20
expect_partner 'activities: time skip [0-9]+ of player 1 ended: applied' 20
# The rebuild hands our NPCs over; a seated one of the game's own is kept
# in its spot, not jumped.
expect 'regions: npc [0-9]+ is now run by player 2' 40
expect 'npc anims: proxy [0-9]+ has no workspot component, already in the game.s own: kept in it, not jumped' 40
pause 20 # settle: the partner's entries follow; a jump would take one out within a tick
reject 'npc anims: proxy [0-9]+ left workspot [0-9]+ [0-9.]+ s after its jump'
reject 'npc anims: proxy [0-9]+ has no workspot component \([0-9]+ of another name\)'
shotpair pair-seated-handover
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
