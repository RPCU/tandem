# Two games, a gang the partner's V provokes, run by the partner's game, fights every V close by: our V 97 m off is left out, drawn in once it comes near the fight, and let go once it is away again
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# npcs.md, "Whom a provoked gang fights". pair-shared-anger the other way
# round: the hooligan is handed to the partner's game before the deed, our V
# gone from it and the partner's beside it (regions.md, Hand-over).
ensure host
partner_join
cmd god on
pcmd god on
read -r x y z yaw <<<"$(spot test-field)"
near="$(awk -v x="$x" 'BEGIN { print x + 7 }') $y $z $yaw"
far="$(awk -v x="$x" 'BEGIN { print x + 97 }') $y $z $yaw"
pat "$near"
pause 3 # settle: the partner's puppet at its new spot on ours before the hooligan spawns; no line shows it
mark
cmd npc spawn 1 Character.rcr_sixthstreet_hooligan_melee1_knife_wa
expect 'npc spawn: 1 gangers ahead' 5
await_report 10 'npc attitude: target npc [1-9][0-9]* Character\.rcr_sixthstreet_hooligan_melee1_knife_wa ' npc attitude target
npc=$(since | sed -nE 's/.*npc attitude: target npc ([0-9]+) Character\.rcr_sixthstreet_hooligan_melee1_knife_wa .*/\1/p' | tail -1)
[ -n "$npc" ] && [ "$npc" != 0 ] || fail "the hooligan is not among the NPCs we run"
# ---- far: left out ----
pmark
at "$far"
expect_partner "regions: handover in: npc $npc from player [0-9]+ health" 20
mark
pmark
pcmd npc attitude provoke "$npc"
expect_partner "npc attitude: our npc $npc provoked by our V: 2 \(turned true\)" 5
expect_partner 'anger: .* turned on player [0-9]+ by what their V did' 5
pause 8 # settle: four rounds of the rule (2 s each), in which it must draw nobody in (time-based)
reject_partner 'anger: .* turns on player [0-9]+ too, close to the fight'
reject "attitudes: proxy $npc to our V 2 "
# ---- near, later: drawn in ----
at "$(awk -v x="$x" 'BEGIN { print x + 14 }') $y $z $yaw"
expect_partner 'anger: .* turns on player [0-9]+ too, close to the fight' 10
cmd npc attitude report
expect "npc attitude: proxy $npc to our V 2 \(its owner's word 2\)" 10
# ---- away again: let go of, the partner's V not ----
pmark
at "$far"
expect_partner 'anger: player [0-9]+ let go of \(got away\)' 10
at test-field
cmd npc spawn clear
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
