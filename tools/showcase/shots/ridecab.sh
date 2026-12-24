# local measure (not for the branch): the vanilla passenger, Nova alone, its V in seat_front_right of its own car driven by the Delamain cab's AutoDrive; a 10 s clip on the same street
# shellcheck shell=bash disable=SC2154,SC2034
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
ensure host name=Nova scene_test=on
cmd god on
cmd police off
[ -z "${SHOWCASE_WEATHER:-}" ] || cmd weather mod "$SHOWCASE_WEATHER"
at "${PLACE:-kabuki-east-road}"
take_car
pause 3
seat=$(
  pilot_file seat <<P
limit 40
needs veh == 1
act exit
wait 5
act mount instant:seat_front_right
wait 6
P
)
$game pilot run "$seat" >"$out/pilot-seat.log" 2>&1 || note "seat pilot: $(tail -2 "$out/pilot-seat.log" | tr '\n' ' ')"
note "seat pilot: $(grep -E 'ok:|fail:' "$out/pilot-seat.log" | tr '\n' ' ' | cut -c1-300)"
cmd vehicle camera fpp
cmd vehicle camera watch on
drive=$(
  pilot_file drive <<P
limit 110
needs veh == 1
act autodrive cab
until auto == 1 timeout 5
wait 90
optional act autodrive off
P
)
pilot_bg ours "$drive"
driver=$!
pause 4
if grep -q FAIL "$out/pilot-drive.log"; then
  query pos position
  fail "cab autodrive refused, our V at $pos: $(grep -E 'FAIL|fail' "$out/pilot-drive.log" | tail -2 | tr '\n' ' ')"
fi
shot cab-seat
pause "${RC_DELAY:-8}"
# at speed before the measure: 6 m in a second (AutoDrive stops at lights and in traffic), up to 40 s
for _ in $(seq 1 40); do
  query pa position
  pause 1
  query pb position
  sp=$(awk -v a="$pa" -v b="$pb" 'BEGIN{split(a,p," ");split(b,q," ");printf "%.0f", sqrt((q[1]-p[1])^2+(q[2]-p[2])^2)}')
  [ "${sp:-0}" -ge 6 ] && break
done
note "speed gate: ${sp:-0} m/s"
cmd vehicle ride watch
cmd vehicle camera watch on
query p0 position
note "clip: start $(date +%T.%3N) at $p0"
rec_start ours
pause 1
[ -z "${RC_DUMP:-}" ] || cmd vehicle camera watch dump 60
pause 9
rec_stop
query p1 position
note "clip: end $(date +%T.%3N) at $p1"
note "clip: moved $(awk -v a="$p0" -v b="$p1" 'BEGIN{split(a,p," ");split(b,q," ");printf "%.1f m", sqrt((q[1]-p[1])^2+(q[2]-p[2])^2)}') (positions as queried, around the 10 s clip)"
cmd vehicle ride watch
expect 'ride watch: our V in seat_front_right' 5 # a passenger, not the driver
cmd vehicle camera watch
wait "$driver" || note "the drive: $(grep -E 'FAIL|WARN' "$out/pilot-drive.log" | tail -1)"
reject 'watchdog: game thread silent'
