# Shot 2b (the coordinator, 21:5x): two players in one car, from Rook's passenger seat: Nova's car on AutoDrive along Kabuki's east road in the evening, 20 s: Rook looks ahead 3 s, turns its head slowly to Nova at the wheel, holds 4 s, looks ahead again; filmed from Rook's eyes
# shellcheck shell=bash disable=SC2154,SC2034
# needs two games
# shellcheck source=/dev/null # (the shots' helpers, tools/showcase/shots/common.sh)
ensure host name=Nova scene_test=on
# shellcheck source=/dev/null
source tools/showcase/shots/common.sh
allow_fallback "workspot not entered"
# shellcheck source=/dev/null
source tools/showcase/shots/chain.sh
showcase_session
at "${PLACE:-kabuki-east-road}"
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
ride_near
pause 3
cmd vehicle camera fpp
pcmd vehicle camera fpp
if [ "${RS_DRIVE:-auto}" = manual ]; then
  # Nova's own hands on the wheel (rideseat 64: AutoDrive plays the driver's
  # relaxed pose, an arm on the sill): the pilot steers to points straight
  # ahead of the car, 50 to 200 m, at RS_SPEED.
  # the car still rolls after the mount (carentry2 73): wait until it stands
  for _ in $(seq 1 15); do
    query pa position
    pause 1
    query pb position
    awk -v a="$pa" -v b="$pb" 'BEGIN { split(a, p, " "); split(b, q, " "); exit !(sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) < 0.2) }' && break
  done
  query car position
  read -r cx cy cz cyaw <<<"$car"
  pts=$(for d in 50 100 150 200; do awk -v x="$cx" -v y="$cy" -v w="$cyaw" -v d="$d" 'BEGIN { a = w * atan2(1, 1) / 45; printf "drive %.2f %.2f speed %s within 8 timeout 25\n", x - d * sin(a), y + d * cos(a), ENVIRON["RS_SPEED"] ? ENVIRON["RS_SPEED"] : 10 }'; done)
  drive=$(
    pilot_file drive <<P
limit 120
needs veh == 1
$pts
optional until speed < 1 timeout 8
P
  )
else
  drive=$(
    pilot_file drive <<P
limit 120
needs veh == 1
act autodrive on
until auto == 1 timeout 5
wait 4
if speed < 1
  optional act autodrive off
  wait 1
  act autodrive on
  until auto == 1 timeout 5
end
# Nova never a statue at the wheel: once Rook's recording runs (the
# shot's "vehicle camera fpp" again, a no-op in the log), it glances at
# Rook as Rook looks at it, then checks its left, eased like a hand.
mark
optional expect vehicle camera: fpp timeout 60
wait 4.5
$(ease right 0.32 0 1.0)
wait 1.5
$(ease right -0.32 0 1.0)
wait 2
$(ease right -0.22 0.04 0.8)
wait 0.8
$(ease right 0.22 -0.04 0.8)
wait 20
optional act autodrive off
P
  )
fi
pilot_bg ours "$drive"
driver=$!
pause 4
if grep -q FAIL "$out/pilot-drive.log"; then
  query pos position
  fail "autodrive refused, our V in its car at $pos: $(grep FAIL "$out/pilot-drive.log" | tail -1)"
fi
# At speed first (8 m/s or more over 1 s).
for _ in $(seq 1 25); do
  query pa position
  pause 1
  query pb position
  sp=$(awk -v a="$pa" -v b="$pb" 'BEGIN{split(a,p," ");split(b,q," ");printf "%.0f", sqrt((q[1]-p[1])^2+(q[2]-p[2])^2)}')
  [ "${sp:-0}" -ge "${RS_MIN:-8}" ] && break
done
note "speed gate ${sp:-0} m/s"
[ "${sp:-0}" -ge "${RS_MIN:-8}" ] || fail "the car did not move (speed gate ${sp:-0} m/s): take 63 stood still on AutoDrive"
# Rook's head: the camera's stick, slow (RS_TURN of its throw for RS_SECS)
# to the left, held, then back as far (no recentring assumed).
turn=${RS_TURN:-0.35} secs=${RS_SECS:-1.8}
head=$(
  pilot_file rook-head <<P
limit 40
wait 3
$(ease right "-$turn" 0 "$secs")
wait 4
$(ease right "$turn" 0 "$secs")
wait 8
P
)
screen_clear partner
rec_start partner
pause 1
pilot_bg partner "$head"
rook=$!
cmd vehicle camera fpp # Nova's glances start (its drive pilot waits for this line)
pause 5
pshot rideseat-head >/dev/null 2>&1 || true # mid-hold: Nova in Rook's view?
wait "$rook" || note "rook's head: $(grep -E 'FAIL|WARN' "$out/pilot-partner-rook-head.log" | tail -2 | tr '\n' ' ')"
rec_stop
wait "$driver" || note "the drive: $(grep -E 'FAIL|WARN' "$out/pilot-drive.log" | tail -1)"
everybody_out
reject_partner 'watchdog: game thread silent'
reject 'watchdog: game thread silent'
