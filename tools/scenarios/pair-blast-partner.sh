# Two games: a frag grenade of our NPC's goes off at the partner's body on our game: how far the body goes here and their V on theirs; the body stays ours
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# With pair-car-partner, compared with the ragdoll on and off. The ganger shoots
# at the partner too: the healths are its bullets' and the blast's.
# To look at: pair-blast-partner (and -partner), a second after the blast.
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
cmd god immortal
pcmd god immortal
pcmd god heal
cmd npc hostile puppets
expect 'npc hostile: now hostile' 15
mark
pmark
cmd touch probe 12 puppet 0
pcmd touch probe 12 v 0
cmd npc hostile blast puppet
expect "npc hostile blast: at the partner's puppet, started true" 5
shotpair pair-blast-partner
happened 1 'blast at the partner'
cmd npc hostile clear
expect "touch probe: player [0-9]+'s body: " 20
expect_partner 'touch probe: our V: ' 15
note "on our game: $(since | grep -aoE "touch probe: player [0-9]+'s body: .*" | tail -1)"
note "on theirs: $(psince | grep -aoE 'touch probe: our V: .*' | tail -1)"
since | grep -aE "puppet [0-9]+: controller detached|player [0-9]+: our controller (gone|back)|player [0-9]+: on foot, its body frozen|own hit on [0-9]+ left to their game \(type 0\)" |
  tail -6 | while read -r line; do note "$line"; done
reject "puppet $pid: controller detached"
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
cmd god off
pcmd god off
