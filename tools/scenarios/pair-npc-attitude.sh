# Two games, an NPC's attitude to each V is its owner's: one of ours our game turns on the partner's V (the game's own provoke, no shot) is hostile to the partner's V on its game within a second, and neutral again once ours calms it
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-20 (sweep, instances a and c)
# needs two games
# npcs.md, "Attitudes". The partner's lines (debug): `attitudes: proxy N to
# our V A (its owner's word)` when its proxy takes our word; `npc attitude
# report` reads it back with the word itself.
ensure host
partner_join
# The hooligan may go for the partner's V once hostile: kept standing.
pcmd god on
pat "$(spot test-field | awk '{ print $1 + 7, $2, $3, $4 }')"
pause 3 # settle: the partner's puppet at its new spot on ours before the hooligan spawns; no line shows it
mark
pmark
# A 6th Street hooligan: neutral to both Vs at the test field (pair-aggro).
cmd npc spawn 1 Character.rcr_sixthstreet_hooligan_melee1_knife_wa
expect 'npc spawn: 1 gangers ahead' 5
# The hooligan among the NPCs we run (shared), named by its id from here on.
await_report 10 'npc attitude: target npc [1-9][0-9]* Character\.rcr_sixthstreet_hooligan_melee1_knife_wa ' npc attitude target
npc=$(since | sed -nE 's/.*npc attitude: target npc ([0-9]+) Character\.rcr_sixthstreet_hooligan_melee1_knife_wa .*/\1/p' | tail -1)
[ -n "$npc" ] && [ "$npc" != 0 ] || fail "the hooligan is not among the NPCs we run"
pause 2 # settle: its proxy on the partner's game (no line names it there)
# ---- turned on the partner's V ----
pmark
cmd npc attitude hostile "$npc"
expect "npc attitude: our npc $npc .* to player [0-9]+: 2 " 5
# (Its state, asked for: the line of a change is not said when its group's
# shared anger turned the proxy first, 2026-12-26.)
await_preport 3 "npc attitude: proxy $npc to our V 2 \(its owner's word 2\)" npc attitude report
# Our V, close to the fight, is drawn in too, whoever did it (npcs.md, "Whom
# a provoked gang fights").
expect 'anger: .* turns on player [0-9]+ too, close to the fight' 10
# ---- calmed ----
pmark
cmd npc attitude neutral "$npc"
expect "npc attitude: our npc $npc .* to player [0-9]+: 1 " 5
expect_partner "attitudes: proxy $npc to our V 1 \(its owner's word\)" 3
pcmd npc attitude report
expect_partner "npc attitude: proxy $npc to our V 1 \(its owner's word 1\)" 10
cmd npc hostile clear
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
