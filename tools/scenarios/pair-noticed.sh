# Two games, who was seen: an enemy 25 m off notices our V (the host); the partner's party list says "Being noticed", then "In combat"
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# presence.md, Party HUD. The meter is the engine's own on the host: its scale
# (0..100) was assumed, the log line gives the number read.
ensure host
partner_join
cmd god on
pcmd god on
cmd npc hostile clear
at test-field
# (The partner's V out of the enemy's sight: beside ours it was the nearer one,
# noticed and fought instead, 2026-12-26.)
pat drake-ave
mark
pmark
cmd npc hostile standing 12
expect 'npc hostile: .* spawning \(true\)' 10
# It looks the way our V did: our V goes round it, 25 m before its eyes.
at "$(spot test-field | awk '{ a = $4 * atan2(1, 1) / 45; print $1 - 37 * sin(a), $2 + 37 * cos(a), $3, $4 + 180 }')"
expect 'presence: an enemy is noticing our V \(meter [0-9.]+\)' 30
expect_partner 'hud: player 1 doing: Being noticed' 5
shotpair pair-noticed
expect_partner 'hud: player 1 doing: In combat' 30
happened 1 'enemies noticing our V'
mark
pmark
cmd npc hostile clear
expect 'presence: no enemy notices our V' 30
expect_partner 'hud: player 1 doing: nothing to say' 60
cmd god off
pcmd god off
