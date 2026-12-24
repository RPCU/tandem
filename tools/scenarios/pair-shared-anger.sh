# Two games, a gang our V provokes fights every V close by: the partner 97 m off is left out, drawn in once it comes near the fight, and let go once it is away again
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# npcs.md, "Whom a provoked gang fights". Our game runs the hooligan, our V
# is the culprit; the partner's is pair-shared-anger-guest.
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
# A 6th Street hooligan: neutral to both Vs at the test field (pair-aggro).
cmd npc spawn 1 Character.rcr_sixthstreet_hooligan_melee1_knife_wa
expect 'npc spawn: 1 gangers ahead' 5
await_report 10 'npc attitude: target npc [1-9][0-9]* Character\.rcr_sixthstreet_hooligan_melee1_knife_wa ' npc attitude target
npc=$(since | sed -nE 's/.*npc attitude: target npc ([0-9]+) Character\.rcr_sixthstreet_hooligan_melee1_knife_wa .*/\1/p' | tail -1)
[ -n "$npc" ] && [ "$npc" != 0 ] || fail "the hooligan is not among the NPCs we run"
# ---- far: left out ----
pat "$far"
pause 3 # settle: our copy of the partner at its far spot before the deed; no line shows it
mark
pmark
cmd npc attitude provoke "$npc"
expect "npc attitude: our npc $npc provoked by our V: 2 \(turned true\)" 5
expect 'anger: .* turned on player [0-9]+ by what their V did' 5
pause 8 # settle: four rounds of the rule (2 s each), in which it must draw nobody in (time-based)
reject 'anger: .* turns on player [0-9]+ too, close to the fight'
reject_partner "attitudes: proxy $npc to our V 2 "
# ---- near, later: drawn in ----
pat "$near"
expect 'anger: .* turns on player [0-9]+ too, close to the fight' 10
pcmd npc attitude report
expect_partner "npc attitude: proxy $npc to our V 2 \(its owner's word 2\)" 10
# ---- away again: let go of, our V not ----
mark
pat "$far"
expect 'anger: player [0-9]+ let go of \(got away\)' 10
reject 'anger: .* turns on player [0-9]+ too, close to the fight'
cmd npc spawn clear
pat "$near"
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
