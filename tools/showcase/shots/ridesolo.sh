# local measure (not for the branch): no co-op (role off), V's own car on AutoDrive, first person; ride watch
# shellcheck shell=bash disable=SC2154,SC2034
secs=${RM_SECS:-30}
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
ensure off name=Nova scene_test=on
cmd god on
cmd police off
[ -z "${SHOWCASE_WEATHER:-}" ] || cmd weather mod "$SHOWCASE_WEATHER"
cmd test give Items.Preset_Lexington_Default
at "${PLACE:-kabuki-east-road}"
printf 'limit 120\nneeds veh == 0\nact summon\nuntil car > 0 and car < 20 timeout 70\nwait 12\nrepeat 12\n  if veh == 0\n    optional act mount\n    wait 2\n  end\n  if veh == 0\n    stick right 0.6 0 0.5\n  end\nend\nuntil veh == 1 and seat == driver timeout 12\n' >"$cache/summon-mount.pilot"
pilot "$cache/summon-mount.pilot"
pause 3
query pos position
note "solo: V at $pos"
cmd vehicle camera fpp
printf 'limit %d\nneeds veh == 1\nact autodrive on\nuntil auto == 1 timeout 5\nwait %d\noptional act autodrive off\n' $((secs + 30)) $((secs + 6)) >"$cache/solo-drive.pilot"
$game pilot run "$cache/solo-drive.pilot" >"$out/pilot-solo-drive.log" 2>&1 &
driver=$!
pause 4
if grep -q FAIL "$out/pilot-solo-drive.log"; then
  query pos position
  fail "autodrive refused, our V in its car at $pos: $(grep FAIL "$out/pilot-solo-drive.log" | tail -1)"
fi
cmd vehicle ride watch
cmd perf
note "measure: start $(date +%T.%3N)"
if [ -n "${RM_CLIP:-}" ]; then
  pause $((secs / 2 - 5))
  rec_start ours
  pause 10
  rec_stop
  pause $((secs - secs / 2 - 5))
else
  pause "$secs"
fi
note "measure: end $(date +%T.%3N)"
cmd vehicle ride watch
cmd vehicle moves
cmd perf
pause 2
wait "$driver" || note "the drive: $(tail -2 "$out/pilot-solo-drive.log" | tr '\n' ' ')"
