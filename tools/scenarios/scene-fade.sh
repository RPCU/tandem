# As a guest watching the host's cutscene through its camera: the host's fade to black darkens our picture over its time and the fade back clears it; the camera's end takes it off
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
ensure join scene_replay=on
peer host --mode front --body male --npc Character.kab_tyger_claws_biker1_ranged1_saratoga_ma --story tools/scenarios/scene-fade.story
expect 'in the session as player' 30
expect "scene: the host's scene begins \(play 1, tier 5" 20
expect 'scene: watching through the host.s camera' 15
expect "scene: the host's scene fades out over 1\.5" 10
expect "scene: the host's fade drawn over our picture" 5
expect "scene: the host's scene fades in over 1" 10
expect "scene: the host's fade taken off our picture" 5
expect 'scene: our own camera again' 15
expect "scene: the host's scene is over" 10
reject 'watchdog: game thread silent'
# A human checks once (docs/architecture/scene-replay.md, in-game checks):
# the picture darkens to black over a second and a half and comes back.
