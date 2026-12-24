# Two games, a gang our V provokes has drawn in the partner, then our V leaves and the partner's game runs the gang: it knows the partner was only drawn in, and lets go of it once it gets away
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# npcs.md, "Whom a provoked gang fights", Handed over
# (NpcHandoverState.drawnIn): before, the partner stayed its enemy for good.
ensure host
partner_join
cmd god on
pcmd god on
read -r x y z yaw <<<"$(spot test-field)"
pat "$(awk -v x="$x" 'BEGIN { print x + 7 }') $y $z $yaw"
pause 3 # settle: the partner's puppet at its new spot on ours before the hooligan spawns; no line shows it
mark
cmd npc spawn 1 Character.rcr_sixthstreet_hooligan_melee1_knife_wa
expect 'npc spawn: 1 gangers ahead' 5
await_report 10 'npc attitude: target npc [1-9][0-9]* Character\.rcr_sixthstreet_hooligan_melee1_knife_wa ' npc attitude target
npc=$(since | sed -nE 's/.*npc attitude: target npc ([0-9]+) Character\.rcr_sixthstreet_hooligan_melee1_knife_wa .*/\1/p' | tail -1)
[ -n "$npc" ] && [ "$npc" != 0 ] || fail "the hooligan is not among the NPCs we run"
cmd npc attitude provoke "$npc"
expect "npc attitude: our npc $npc provoked by our V: 2 \(turned true\)" 5
expect 'anger: .* turns on player [0-9]+ too, close to the fight' 8
# ---- the partner's game runs it now ----
pmark
at "$(awk -v x="$x" 'BEGIN { print x + 97 }') $y $z $yaw"
expect_partner "regions: handover in: npc $npc from player [0-9]+ health" 20
happened "$(psince | grep -cE "regions: handover in: npc $npc from player [0-9]+ health" || true)" 'angry NPC handed over to the partner'
# ---- the partner gets away: let go of ----
pat "$(awk -v x="$x" 'BEGIN { print x - 80 }') $y $z $yaw"
expect_partner 'anger: player [0-9]+ let go of \((got away|it calmed)\)' 12
at test-field
cmd npc spawn clear
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
