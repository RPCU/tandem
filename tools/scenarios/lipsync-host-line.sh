# As a guest beside the host: the host V's line of its scene moves its puppet's mouth (the line's own lipsync clip from the scene's set, at the line's time), and the set is let go at its end
# shellcheck shell=bash disable=SC2317,SC2154
# regression: passed in game 2026-12-21 (sweep, instance a)
# Scene replay is off by default (not yet verified in game): turned on here.
# The game's voice-over in English (the scene's own set; another language
# needs its lipmap's entry, research story.md §13.403).
ensure join scene_replay=on
# The host 1.2 m ahead of our V, still and upright, facing it: its face
# fills the frames below (--mode front alone sways 2 m and crouches).
# The same line as lipsync-voice-tone: a line heard here in the last 30 s is not
# voiced again (presence::HeardLines), so one run just after the other waits.
pause 31
peer host --mode front --ahead 1.2 --body male --story tools/scenarios/lipsync-host-line.story
expect 'in the session as player' 30
expect "scene: the host's scene begins \(play 1, tier 4" 20
expect 'scene: line voiced \(npc 0, player 1' 15
expect 'lipsync: line 14CAC8407C2B6000 plays on [0-9]+ \(m_14CAC8407C2B6000, [0-9.]+ s, set 0x[0-9a-f]+\)' 10
# To look at: the puppet's mouth moving (on the head's own face rig, the
# set's on another: fpp-poses.md, "V's face"). Three frames about 300 ms
# apart during the line, lipsync-host-line-1..3.png: the jaw and lips
# differ between them when the clip plays (closed, then open, 2026-12-21);
# the same face in all three is a mouth that does not follow. Not closer:
# gamescope drops a screenshot asked while another is taken (the second
# of three asked 150 ms apart never came).
if [ "$instance" != main ]; then
  frames=()
  for k in 1 2 3; do
    tools/instance.sh shot "$instance" "lipsync-host-line-$k.png" >/dev/null &
    frames+=($!)
    sleep 0.3
  done
  # Only these: a bare wait also waits for the harness's log mirrors.
  wait "${frames[@]}" || true
  mkdir -p "$out"
  for k in 1 2 3; do
    remote "cat '$(dirname "$dir")/run/lipsync-host-line-$k.png'" >"$out/lipsync-host-line-$k.png" ||
      note "frame $k not taken"
  done
else
  shot lipsync-host-line
fi
expect "scene: the host's scene is over" 20
reject 'engine: .*lipsync off'
reject 'degraded: fallback v lipsync'
