# local measure (not for the branch): the clock fix (no camera watch, no ride early): Nova drives its own car on AutoDrive, Rook rides; two 10 s windows at 6 m/s or more, each filmed on the passenger's game (one recorder), ride watches on both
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
drive=$(
  pilot_file drive <<P
limit ${RC_LIMIT:-150}
needs veh == 1
trigger lt 1 1.5
wait 1
act autodrive on
until auto == 1 timeout 5
wait ${RC_WAIT:-130}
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
for w in 1 2; do
  for _ in $(seq 1 40); do
    query pa position
    pause 1
    query pb position
    sp=$(awk -v a="$pa" -v b="$pb" 'BEGIN{split(a,p," ");split(b,q," ");printf "%.0f", sqrt((q[1]-p[1])^2+(q[2]-p[2])^2)}')
    [ "${sp:-0}" -ge 6 ] && break
  done
  note "window $w: speed gate ${sp:-0} m/s"
  cmd vehicle ride watch
  pcmd vehicle ride watch
  query p0 position
  note "window $w: start $(date +%T.%3N) at $p0"
  name0=$name
  name="$name0-w$w"
  rec_start partner
  pause 10
  rec_stop
  name=$name0
  query p1 position
  note "window $w: end $(date +%T.%3N), moved $(awk -v a="$p0" -v b="$p1" 'BEGIN{split(a,p," ");split(b,q," ");printf "%.1f m", sqrt((q[1]-p[1])^2+(q[2]-p[2])^2)}')"
  cmd vehicle ride watch
  pcmd vehicle ride watch
  pause 2
done
pcmd vehicle moves
wait "$driver" || note "the drive: $(grep -E 'FAIL|WARN' "$out/pilot-drive.log" | tail -1)"
reject_partner 'watchdog: game thread silent'
reject 'watchdog: game thread silent'
