# Two games: the partner rides in our car through a busy street by day; a still and the car list of its screen every 2 s: how many cars drive with nobody in them, and for how long (numbers, no verdict of its own)
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
cmd god on
pcmd god on
cmd police off
at "${DRIVE_AT:-test-field}"
take_car
await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
pcmd vehicle ride
await_value seated '~' ' seat_front_right ' 15 mounted player "$pid"
{
  echo "limit $((${DRIVE_S:-120} + 40))"
  echo 'needs veh == 1'
  echo 'until autoavail == 1 timeout 15'
  echo 'act autodrive on'
  echo 'until auto == 1 timeout 5'
  echo "wait ${DRIVE_S:-120}"
  echo 'optional act autodrive off'
  echo 'trigger lt 1 3'
  echo 'optional until speed < 0.5 timeout 10'
} >"$out/traffic-drive.pilot"
mark
pmark
$game pilot run "$out/traffic-drive.pilot" >"$out/pilot-drive.log" 2>&1 &
driver=$!
n=0
while kill -0 "$driver" 2>/dev/null; do
  next=$((SECONDS + 2))
  n=$((n + 1))
  cmd street list
  pcmd street list
  pcmd npc riders
  cmd npc riders
  pshot "$(printf 'traffic-%03d' "$n")" || true
  while ((SECONDS < next)); do sleep 0.1; done # time-based: a still every 2 s
done
wait "$driver" || note "the drive: $(grep -E 'FAIL|WARN' "$out/pilot-drive.log" | tail -1)"
synced
psynced
since >"$out/street-ours.log"
psince >"$out/street-partner.log"
happened "$n" "stills of the partner's screen"
pcmd vehicle unride
$game pilot run tools/pilot/routines/stop-and-leave.pilot >"$out/pilot-off.log" 2>&1 || true
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
