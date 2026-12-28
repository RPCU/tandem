# Two games: a frag grenade of our NPC's goes off at the partner's body on our game: how far the body goes here and their V on theirs; the body stays ours
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# With pair-car-partner, compared with the ragdoll on and off. The ganger shoots
# at the partner too: the healths are its bullets' and the blast's (its own: the note).
# To look at: pair-blast-partner (and -partner), a second after the blast.
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
cmd god immortal
pcmd god immortal
pcmd god heal
# Hostile to them and fighting: a grenade of one that is not takes no health and
# throws nobody (2026-12-28: the hit came, neither body moved, on both builds).
cmd npc threats spawn puppets side one
expect 'threats: 1 hostile ' 10
expect_partner "shots: npc [0-9]+'s shot at us fired from its proxy" 40
pcmd god heal
mark
pmark
cmd touch probe 12 puppet 0
pcmd touch probe 12 v 0
cmd npc hostile blast puppet
expect "npc hostile blast: at the partner's puppet, started true" 5
shotpair pair-blast-partner
# The blast (type 3) took health: else nothing is shown either way.
for _ in 1 2 3; do
  pause 1 # settle: its hit through the damage pipeline
  if since | has -E "hit player [0-9]+'s puppet: .*, type 3, "; then break; fi
  cmd npc hostile blast puppet
done
hurt=$(since | grep -aoE "hit player [0-9]+'s puppet: .*, type 3, " | tail -1)
[ -n "$hurt" ] || fail 'staging: the blast hurt nobody'
note "the blast: $hurt"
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
