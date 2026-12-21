# As a guest beside the host: the host V's line of its scene moves its puppet's mouth (the line's own lipsync clip from the scene's set, at the line's time), and the set is let go at its end
# shellcheck shell=bash disable=SC2317
# Scene replay is off by default (not yet verified in game): turned on here.
# The game's voice-over in English (the scene's own set; another language
# needs its lipmap's entry, research story.md §13.403).
ensure join scene_replay=on
peer host --mode front --body male --story tools/scenarios/lipsync-host-line.story
expect 'in the session as player' 30
expect "scene: the host's scene begins \(play 1, tier 4" 20
expect 'scene: line voiced \(npc 0, player 1' 15
expect 'lipsync: line 14CAC8407C2B6000 plays on [0-9]+ \(m_14CAC8407C2B6000, [0-9.]+ s, set 0x[0-9a-f]+\)' 10
# To look at: the puppet's mouth moving (on the head's own face rig, the
# set's on another: fpp-poses.md, "V's face").
shot lipsync-host-line
expect "scene: the host's scene is over" 20
reject 'engine: .*lipsync off'
reject 'degraded: fallback v lipsync'
