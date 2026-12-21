# As a guest beside the host: a prop of its scene in the actor's hand sits the way the host's actor holds it, set again when the host's grip moves
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instance c)
ensure join scene_replay=on
peer host --mode front --body male --npc Character.kab_tyger_claws_biker1_ranged1_saratoga_ma --story tools/scenarios/scene-grip.story
expect 'in the session as player' 30
expect "scene: the host's scene begins \(play 1, tier 4" 20
expect 'scene: prop 1 in the hand of npc 50000' 15
expect 'scene: prop 1 set to the host.s grip' 10
expect 'scene: prop 1 sits in its hand as the host.s' 5
# The host's grip moved: set again.
expect 'scene: prop 1 set to the host.s grip' 10
expect 'scene: prop 1 sits in its hand as the host.s' 5
expect 'scene: prop 1 gone' 10
expect "scene: the host's scene is over" 10
reject 'did not take the host.s grip'
reject 'watchdog: game thread silent'
# A human checks once (docs/architecture/scene-replay.md, in-game checks):
# the inhaler turns in the Tyger Claw's hand at 8 s and again at 12 s.
