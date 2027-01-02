# Two games: an enemy of the host's killed: the same loot on its body and on the partner's copy, its gun too; the partner takes all: gone from ours
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# loot.md, "Shared loot". To look at, in $out: the gun on the ground beside
# the body on both screens (pair-loot-corpse), gone with what is taken.
ensure host
partner_join
cmd npc spawn 3
expect 'npc spawn: 3 gangers ahead' 10
pause 6 # the partner's copies spawn
mark
pmark
cmd test query corpses kill
expect 'corpse test: [1-9] ganger' 10
expect_partner 'loot: proxy corpse .* item\(s\)' 15
pause 4 # settle: each body's list said, asked for and put in
cmd loot body
pcmd loot body
expect 'loot near: thing [01]:[0-9]+, .* state 2, ' 5
expect_partner 'loot near: thing [01]:[0-9]+, .* state 2, ' 5
thing=$(psince | grep -oE 'loot near: thing [01]:[0-9]+' | tail -1 | grep -oE '[01]:[0-9]+')
shotpair pair-loot-corpse
pcmd loot body empty
expect_partner 'loot body empty: [0-9a-f]+: true' 5
expect_partner "loot: our V took 0x[0-9a-f]+ x[0-9]+ of thing " 10
expect "loot: player [0-9]+ took 0x[0-9a-f]+ x[0-9]+ of thing " 10
expect "loot: thing ${thing%%:*}:.* change\(s\) to our copy" 15
reject 'degraded: fallback loot not shared'
reject_partner 'degraded: fallback loot not shared'
reject 'watchdog: game thread silent'
