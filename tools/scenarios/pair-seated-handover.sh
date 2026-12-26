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
# (Its number: 2 only in a session whose first guest it is.)
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
pause 15 # settle: the hall's passers-by shared and the partner's copies seated
# Those of ours in a spot of the game's now, by npc id: the ones to follow.
cmd npc list
expect 'npc list: [0-9]+ ours, [0-9]+ proxies' 10
synced
seated=$(since | sed -nE 's/.*npc list: ([0-9]+) ours [^ ]+ at .* alive spot ([^ ]+).*/\1 \2/p' | awk '$2 != "none" && $2 != "seat" { print $1 }' | sort -u)
note "$(grep -c . <<<"$seated" || true) of our NPCs in a spot before the skip"
[ -n "$seated" ] || fail "none of our NPCs sits, leans or lies in a spot at V's building: nothing to hand over"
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
expect "regions: npc [0-9]+ is now run by player $pid " 40
pause 20 # settle: the partner's entries follow; a jump would take one out within a tick
# (The skip's hour may empty the hall: none of the seated handed over is no
# verdict.)
handed=$(since | sed -nE "s/.*regions: npc ([0-9]+) is now run by player $pid .*/\1/p" | sort -u)
# Only those the partner kept: a skip that rebuilds both games' streets may hand
# them back at once (0.14 s, 2026-12-26 16:20:39), before any copy follows its
# owner's spot. Nor one in a car: its seat is no spot of the hall.
back=$(since | sed -nE "s/.*regions: npc ([0-9]+) is ours to run, from player $pid .*/\1/p" | sort -u)
riding=$(since | sed -nE "s/.*npcs: (proxy )?([0-9]+) (sits|seated) in seat_.*/\2/p; s/.*regions: npc ([0-9]+) went with its seat's vehicle.*/\1/p" | sort -u)
both=$(comm -12 <(printf '%s\n' "$seated") <(printf '%s\n' "$handed") | grep -vxF -f <(printf '%s\n' "$back" "$riding" | grep .) | tr '\n' ' ' || true)
note "handed over: $(grep -c . <<<"$handed" || true); handed back within 20 s: $(grep -c . <<<"$back" || true); in cars: $(grep -c . <<<"$riding" || true); seated and kept by the partner: ${both:-none}"
happened "$(wc -w <<<"$both")" 'seated NPCs handed over by the skip and kept by the partner'
staged
reject 'npc anims: proxy [0-9]+ left workspot [0-9]+ [0-9.]+ s after its jump'
reject 'npc anims: proxy [0-9]+ has no workspot component \([0-9]+ of another name\)'
# (Said of a body in the game's own spot with no component of ours: how many
# there are is the place's matter, 0 of 15 handed over on 2026-12-26.)
note "bodies in the game's own spot kept there: $(since | grep -c 'has no workspot component, already in the game.s own: kept in it, not jumped' || true)"
shotpair pair-seated-handover
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
