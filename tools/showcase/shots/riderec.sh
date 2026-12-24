# local measure (not for the branch): car-record: Nova drives on AutoDrive, Rook rides; camera watch on both; for early off then on: at 6 m/s or more, the partner filmed and `vehicle ride record 20` on both games started together, each start's second noted
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
showcase_session
at "${PLACE:-kabuki-east-road}"
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
pcmd vehicle ride
expect_partner "vehicle ride: in player 1's car, seat seat_front_right" 10
pause 3
cmd vehicle camera fpp
pcmd vehicle camera fpp
cmd vehicle camera watch on
pcmd vehicle camera watch on
drive=$(
  pilot_file drive <<P
limit ${RC_LIMIT:-170}
needs veh == 1
trigger lt 1 1.5
wait 1
act autodrive on
until auto == 1 timeout 5
wait ${RC_WAIT:-150}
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
pause "${RC_DELAY:-8}"
for mode in ${RR_MODES:-off on}; do
  pcmd vehicle ride early "$mode"
  expect_partner "vehicle ride early: $mode, done" 5
  for _ in $(seq 1 40); do
    query pa position
    pause 1
    query pb position
    sp=$(awk -v a="$pa" -v b="$pb" 'BEGIN{split(a,p," ");split(b,q," ");printf "%.0f", sqrt((q[1]-p[1])^2+(q[2]-p[2])^2)}')
    [ "${sp:-0}" -ge 6 ] && break
  done
  note "early $mode: speed gate ${sp:-0} m/s"
  screen_clear partner
  name0=$name
  name="$name0-early$mode"
  rec_start partner
  note "early $mode: clip start $(date +%T.%3N)"
  pcmd vehicle ride record 20
  cmd vehicle ride record 20
  note "early $mode: record asked $(date +%T.%3N)"
  if [ -n "${RR_DILATE:-}" ]; then
    pause 5
    pcmd vehicle camera watch
    pcmd vehicle camera watch on
    pcmd time test 0.2 5
    note "early $mode: dilation 0.2 for 5 s asked on the partner $(date +%T.%3N) (camera watch report before it)"
    pause 5
    pcmd vehicle camera watch
    pcmd vehicle camera watch on
    note "early $mode: 5 s after the dilation's start $(date +%T.%3N) (camera watch report: during)"
    pause 5
    pcmd vehicle camera watch
    pcmd vehicle camera watch on
    note "early $mode: 10 s after $(date +%T.%3N) (camera watch report: just after)"
    pause 6
  else
    pause 21
  fi
  rec_stop
  name=$name0
  note "early $mode: clip end $(date +%T.%3N)"
  pause 3
done
cmd vehicle camera watch
pcmd vehicle camera watch
pcmd vehicle ride early
pcmd vehicle moves
wait "$driver" || note "the drive: $(grep -E 'FAIL|WARN' "$out/pilot-drive.log" | tail -1)"
reject_partner 'watchdog: game thread silent'
reject 'watchdog: game thread silent'
