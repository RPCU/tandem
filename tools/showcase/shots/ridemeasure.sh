# local measure (not for the branch): the co-op ride, Nova driving by AutoDrive, Rook in the passenger seat, both first person; ride watch on both
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
secs=${RM_SECS:-30}
showcase_session
at "${PLACE:-kabuki-east-road}"
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_front_right" 10
pause 3
cmd vehicle camera fpp
pcmd vehicle camera "${RM_PCAM:-fpp}"
drive=$(
  pilot_file drive <<P
limit $((secs + 30))
needs veh == 1
act autodrive on
until auto == 1 timeout 5
$(if [ "${RM_DRIVE:-auto}" = rough ]; then printf 'wait 12\nact autodrive off\ntrigger lt 1 1.5\nwait 1\ntrigger rt 1 1.5\nstick left -1 0 1.2\ntrigger rt 1 2\nstick left 1 0 0.8\ntrigger rt 1 2.5\ntrigger lt 1 1.5\nwait 2\ntrigger rt 1 2\nstick left 1 0 1\ntrigger rt 1 2\ntrigger lt 1 2\n'; else printf 'wait %d\noptional act autodrive off\n' $((secs + 6)); fi)
P
)
pilot_bg ours "$drive"
driver=$!
pause 4 # under way
if grep -q FAIL "$out/pilot-drive.log"; then
  query pos position
  fail "autodrive refused, our V in its car at $pos: $(grep FAIL "$out/pilot-drive.log" | tail -1)"
fi
cmd vehicle ride watch
pcmd vehicle ride watch
cmd perf
pcmd perf
pcmd vehicle moves
note "measure: start $(date +%T.%3N)"
if [ -n "${RM_CLIP:-}" ]; then
  pause $((secs / 2 - 5))
  rec_start "$RM_CLIP"
  pause 10
  rec_stop
  pause $((secs - secs / 2 - 5))
else
  pause "$secs"
fi
note "measure: end $(date +%T.%3N)"
cmd vehicle ride watch
pcmd vehicle ride watch
pcmd vehicle moves
cmd vehicle moves
expect 'ride watch: our car, [0-9]+ frames, top speed ([3-9]|[1-9][0-9])' 5 # the car moved
cmd perf
pcmd perf
pause 2
wait "$driver" || note "the drive: $(grep -E 'FAIL|WARN' "$out/pilot-drive.log" | tail -1)"
