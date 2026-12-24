# As a guest beside the host, a woman's V: her line of a scene moves her puppet's mouth by its own clip; her barks, which have none, move it plainly, for as long as they are said and no longer when cut
# shellcheck shell=bash disable=SC2317,SC2154
ensure join scene_replay=on
# A line heard here in the last 30 s is not voiced again (presence::HeardLines):
# lipsync-host-line and lipsync-voice-tone say the same one.
pause 31
# Three frames about 300 ms apart: the mouth's shape differs between them.
frames() {
  local k name=$1 taken=()
  if [ "$instance" = main ]; then
    shot "$name"
    return
  fi
  for k in 1 2 3; do
    tools/instance.sh shot "$instance" "$name-$k.png" >/dev/null &
    taken+=($!)
    sleep 0.3
  done
  # Only these: a bare wait also waits for the harness's log mirrors.
  wait "${taken[@]}" || true
  mkdir -p "$out"
  for k in 1 2 3; do
    remote "cat '$(dirname "$dir")/run/$name-$k.png'" >"$out/$name-$k.png" ||
      note "frame $name-$k not taken"
  done
}
peer host --mode front --ahead 1.2 --body female --voice female --story tools/scenarios/lipsync-woman.story
expect 'in the session as player' 30
expect "scene: the host's scene begins \(play 1, tier 4" 20
expect 'lipsync: line 14CAC8407C2B6000 plays on [0-9]+ \(f_14CAC8407C2B6000, [0-9.]+ s, set 0x[0-9a-f]+\)' 20
frames lipsync-woman-line
expect "scene: the host's scene is over" 20
shot lipsync-woman-line-after # the mouth shut again
expect 'lipsync: line 14CAC22F732B6000 moves the mouth of [0-9]+ plainly for 4.00 s \(a bark; ' 20
frames lipsync-woman-bark
expect 'lipsync: line 14CAC22F732B6000 is said: its mouth rests' 8
shot lipsync-woman-bark-after # shut again
expect 'lipsync: line 14CACA48532B6000 moves the mouth of [0-9]+ plainly for 8.00 s \(a bark; ' 20
expect 'lipsync: line 14CACA48532B6000 is stopped: its mouth rests' 6
expect 'lipsync: line 30832AA97845A000 is only heard, not said' 20
reject 'lipsync: line 14CACA48532B6000 is said'
reject 'engine: .*lipsync off'
reject 'degraded: fallback v lipsync'
