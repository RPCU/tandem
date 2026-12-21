# As a guest beside the host: the host V has a male body and the female voice (its look's voice tone); its line plays in her recording and its puppet's mouth follows her clip (f_…), not its body's
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instance a)
# lipsync-host-line's line (the story and the spot), the mock's look saying
# the other voice (`--voice female`, Appearance.voice): the voice and the
# clip follow the voice tone (lipsync::SpeakingVoice, scene-replay.md §5).
ensure join scene_replay=on
# The same line as lipsync-host-line: a line heard here in the last 30 s is not
# voiced again (presence::HeardLines), so one run just after the other waits.
pause 31
peer host --mode front --ahead 1.2 --body male --voice female --story tools/scenarios/lipsync-host-line.story
expect 'in the session as player' 30
expect_peer 'our look: random .*, female voice' 10
expect "scene: the host's scene begins \(play 1, tier 4" 20
expect "scene: line voiced \(npc 0, player 1, .*their V's voice" 15
expect 'lipsync: line 14CAC8407C2B6000 plays on [0-9]+ \(f_14CAC8407C2B6000, [0-9.]+ s, set 0x[0-9a-f]+\)' 10
reject 'lipsync: line 14CAC8407C2B6000 plays on [0-9]+ \(m_'
shot lipsync-voice-tone
expect "scene: the host's scene is over" 20
reject 'engine: .*lipsync off'
reject 'degraded: fallback v lipsync'
