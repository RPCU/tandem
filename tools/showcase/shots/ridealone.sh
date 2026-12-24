# local measure (not for the branch): the reference, Nova hosting alone (no partner), V's own car on AutoDrive, first person; ride watch
# shellcheck shell=bash disable=SC2154,SC2034
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
secs=${RM_SECS:-30}
ensure host name=Nova scene_test=on
cmd god on
cmd police off
[ -z "${SHOWCASE_WEATHER:-}" ] || cmd weather mod "$SHOWCASE_WEATHER"
at "${PLACE:-kabuki-east-road}"
take_car
pause 3
cmd vehicle camera fpp
cmd vehicle camera watch on
drive=$(
  pilot_file drive <<P
limit $((secs + 30))
needs veh == 1
act autodrive on
until auto == 1 timeout 5
wait $((secs + 6))
optional act autodrive off
P
)
pilot_bg ours "$drive"
driver=$!
pause 4
if grep -q FAIL "$out/pilot-drive.log"; then
  query pos position
  fail "autodrive refused, our V in its car at $pos: $(grep FAIL "$out/pilot-drive.log" | tail -1)"
fi
cmd vehicle ride watch
cmd vehicle camera watch on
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
expect 'ride watch: our car, [0-9]+ frames, top speed ([3-9]|[1-9][0-9])' 5 # the car moved
cmd vehicle camera watch
cmd perf
pause 2
wait "$driver" || note "the drive: $(grep -E 'FAIL|WARN' "$out/pilot-drive.log" | tail -1)"
