# Two games, listening in (scene-replay.md §14) on a real conversation: our V (the host) at Viktor's clinic, its own dialogue (a real scene, classified minor) held by our V, Viktor (an NPC our game shares, a few metres off) says a line, and the partner 4 m off hears it on Viktor's copy with its subtitle; screenshot pair
# shellcheck shell=bash disable=SC2317,SC2154,SC2034
# needs two games
# regression: passed in game 2026-12-21 (sweep, instances a and c)
# No line of our V's here (pair-listen-far's fallback): the line must be an
# NPC's. Viktor's dialogue holds our V as it walks in (its tier 2) and is
# classified from its resource loaded by path (2026-12-05: listened in,
# Viktor npc 11, 3 m). It says nothing until it is started or V chooses:
# tried in turn, each given 15 s for an NPC's line: the scene's own
# (nothing), the dialogue's start played again (story scene play, its
# entry: the greeting), then our V's choice key on its hub (up to two
# picks, the game's own key). Our V stands at Viktor's stool (TALK_AT,
# vik-stool: his talk choice within reach; from vik-clinic, 5 m off, no hub
# ever came up, 2026-12-06), the partner 4 m off the clinic's spot.
viktor=${SCENE:-base\\quest\\tertiary_characters\\default_dialogues\\victor_vector_default.scene}
entry=${ENTRY-victor_vector_default_start}
allow_fallback "listen hub"
allow_fallback "listen face"
allow_fallback "v lipsync"
allow_fallback "workspot not entered"
ensure host scene_test=on
scene_at=${SCENE_AT:-vik-clinic}
talk_at=${TALK_AT:-vik-stool}
PARTNER_KEYS=scene_test=on
partner_join
pmark
# Read from before the teleport: the clinic's dialogue takes our V as it
# arrives, before at returns.
log_file=$(remote "cd '$dir'; ls -t red4ext/logs/tandem-*.log | head -1")
log_from=$(remote "wc -l < '$dir/$log_file'")
at "$talk_at"
pat "$(spot "$scene_at" | awk '{ print $1 + 4, $2, $3, $4 }')"
mark
ours_since() { remote "tail -n +$((log_from + 1)) '$dir/$log_file'"; }
held=''
for _ in $(seq 1 15); do
  if ours_since | has -aE 'listen: our conversation 0x[0-9a-f]+ plays for the players near'; then
    held=1
    break
  fi
  pause 1 # settle: the clinic's dialogue taking our V, read once a second (15 s at most)
done
[ -n "$held" ] || fail "no conversation of ours listened in at the clinic: $(ours_since | grep -aE 'scenes: 0x|story: (our scene tier|private|our conversation)' | tail -3 | sed 's/.*\] //' | tr '\n' '|' | cut -c1-240)"
expect_partner 'listen: .+.s conversation [0-9]+ begins \(play [0-9]+, .* s in\): we listen in' 15
# An NPC's line said: "(npc N, …)" with N not 0.
npc_line='listen: our line said for the players near \(npc [1-9][0-9]*,'
spoken() { ours_since | has -aE "$npc_line"; }
wait_line() {
  local i
  for i in $(seq 1 15); do
    spoken && return 0
    pause 1 # settle: an NPC's line of the conversation, read once a second (15 s at most)
  done
  return 1
}
how='the scene by itself'
if ! wait_line; then
  how='its start played again'
  cmd story scene play cast on
  # shellcheck disable=SC2086 # (no entry: none passed)
  cmd story scene play "$viktor" $entry
  expect 'scene play: (playing|refused)' 15
  if ! wait_line; then
    for pick in 1 2; do
      how="our V's choice (pick $pick)"
      cmd test choice
      expect 'test choice: ' 5
      $game key 33 >/dev/null || true
      ! wait_line || break
    done
  fi
fi
cmd story scene play state
expect 'scene play: state: ' 5
spoken || fail "no NPC's line of our conversation said for the players near (tried: $how): $(ours_since | grep -aE 'listen: (a line|our line|npc)|test choice: |scene play: (state|refused)' | tail -4 | sed 's/.*\] //' | tr '\n' '|' | cut -c1-300)"
note "$(ours_since | grep -aE "$npc_line" | tail -1 | sed 's/.*listen: //') ($how)"
# Heard by the partner on Viktor's copy, its subtitle shown.
expect_partner 'listen: .+.s line [0-9]+ \(npc [1-9][0-9]*.*\): voiced, subtitle shown' 15
pcmd test query subtitles
expect_partner 'test query: subtitles = ' 5
psince | grep -F 'test query: subtitles = ' | tail -1 | has 'stand-in' || note "the partner's board shows no stand-in now (the line may be over): $(psince | grep -F 'test query: subtitles = ' | tail -1 | sed 's/.*subtitles = //' | cut -c1-160)"
shotpair pair-listen-npc-1
cmd story scene play stop
cmd story scene play cast off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
