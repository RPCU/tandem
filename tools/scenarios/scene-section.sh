# As a guest beside the host: the section its scene system says the scene entered is told to us with its time, a second one too, and the scene's end forgets it
# shellcheck shell=bash disable=SC2317
# regression: passed in game 2026-12-21 (sweep, instances a and c)
ensure join scene_replay=on
peer host --mode front --body male --npc Character.kab_tyger_claws_biker1_ranged1_saratoga_ma --story tools/scenarios/scene-section.story
expect 'in the session as player' 30
expect "scene: the host's scene begins \(play 1, tier 4" 20
expect "scene: the host's scene is in section [1-9][0-9]* \([0-9.]+ s in\)" 10
cmd story scene report
expect 'scene: section [1-9][0-9]* \([0-9.]+ s in\)' 5
expect "scene: the host's scene is in section [1-9][0-9]* \([0-9.]+ s in\)" 10
expect "scene: the host's scene is over" 10
cmd story scene report
expect 'scene: section 0 \(' 5
reject 'watchdog: game thread silent'
