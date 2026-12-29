# Two games, who was seen: an enemy 25 m off notices our V (the host); the partner's party list says "Being noticed", then "In combat"
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# presence.md, Party HUD. The meter is the engine's own on the host, 0..100 (26
# and 30 read as it was said, shown 3 to 3.5 s: 2026-12-26).
ensure host
partner_join
cmd god on
pcmd god on
cmd npc hostile clear
at test-field
# The partner 700 m off: the enemy has our V alone to look at (beside ours, it
# fought the partner: "npc hostile" gives it every puppet as a threat, which
# "unaware" does not, 2026-12-26). What the list says needs no puppet in sight.
pat drake-ave
mark
pmark
# In front of our V, 25 m off, turned to it, told of nobody: it notices our V by
# its own eyes. (Our V stays where it is: walked round, it stood behind it.)
cmd npc hostile unaware standing 25
expect 'npc hostile: .* spawning \(true\)' 10
expect 'presence: an enemy is noticing our V \(meter [0-9.]+\)' 30
expect_partner 'hud: player 1 doing: Being noticed' 5
shotpair pair-noticed
expect_partner 'hud: player 1 doing: In combat' 30
expect "npc hostile: combat target our V" 15
reject "npc hostile: combat target player"
# It fights now, and notices no more: said within a second of "In combat", so
# before any new mark (2026-12-27).
expect 'presence: no enemy notices our V' 30
happened 1 'enemies noticing our V'
mark
pmark
cmd npc hostile clear
expect_partner 'hud: player 1 doing: nothing to say' 60
cmd god off
pcmd god off
