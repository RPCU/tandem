# Two games: whoever scans slows everybody in the bubble alike. On foot the partner is slowed within 150 m and free beyond; the passenger scans at 10 m/s and the shared car crawls on both games, then goes on at its speed; a partner in a car of its own is slowed too
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# time.md, "The scanner's slow time is a bubble too". The scan is `time scan`:
# the dilation as the scanner's state sets it, at its own 0.03, for the time
# asked (pair-seat-hacks scans with the keys).
# To look at: pair-scan-bubble-*: the car and the street around it on both
# screens while a V scans; on the passenger's, the wheels and the
# speedometer (the copy is told a fifth of its speed there: moves::kStepMin).
allow_fallback "hit shown by twitch"
scan=0.03
scans=0 # begun with the other V near or aboard
metres() { awk -v a="$1" -v b="$2" 'BEGIN { split(a, p, " "); split(b, q, " "); printf "%.2f", sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) }'; }
# way NAME PLAYER LEAST MOST: how far that player's car goes in about a
# second, on both games: between LEAST and MOST metres.
way() {
  local name=$1 who=$2 least=$3 most=$4 from1='' to1='' from2='' to2='' here there
  query from1 car player "$who"
  pquery from2 car player "$who"
  pause 1 # settle: the second the way is measured over (time-based)
  query to1 car player "$who"
  pquery to2 car player "$who"
  here=$(metres "$from1" "$to1") there=$(metres "$from2" "$to2")
  note "$name: player $who's car went $here m on our game, $there m on the partner's (between $least and $most)"
  awk -v h="$here" -v t="$there" -v l="$least" -v m="$most" 'BEGIN { exit !(h >= l && t >= l && h <= m && t <= m) }' ||
    fail "$name: $here m on our game, $there m on the partner's, not between $least and $most"
}
# road AHEAD: that many metres along jumps-street from its spot (its yaw).
road() { spot jumps-street | awk -v d="$1" '{ a = $4 * atan2(1, 1) / 45; printf "%.1f %.1f", $1 - d * sin(a), $2 + d * cos(a) }'; }
# However it ends: the drive's pilot stopped while the world still runs, the
# car braked, its driver out, the partner out of it. A failed run left the
# pilot at the wheel, the next reset's loading screen took its key's release,
# and our V walked off the test field under every scenario after it
# (2026-12-24).
driver='' wheel='' # the drive's pilot; whose V is at the wheel: ours, partner
# end_ssh PID: the pilot's connections under this process of ours: the pilot
# lets its keys go as its connection goes.
end_ssh() {
  local child
  for child in $(pgrep -P "$1"); do end_ssh "$child"; done
  [ "$(ps -o comm= -p "$1" 2>/dev/null)" != ssh ] || kill "$1" 2>/dev/null || true
}
scan_off() {
  if [ -n "$driver" ] && kill -0 "$driver" 2>/dev/null; then
    end_ssh "$driver"
    wait "$driver" 2>/dev/null || true
    sleep 1 # the pilot on the game machine lets go and ends
  fi
  driver=''
  case $wheel in
  ours)
    pcmd vehicle unride >/dev/null 2>&1 || true
    $game pilot run tools/pilot/routines/stop-and-leave.pilot >"$out/pilot-off.log" 2>&1 || true
    ;;
  partner) pgame pilot run tools/pilot/routines/stop-and-leave.pilot >"$out/pilot-off.log" 2>&1 || true ;;
  esac
  wheel=''
}
# (The harness's own trap goes with it: tools/scenario.sh.)
trap 'scan_off || true; phase_report; early_stop; mirrors_stop; relay_stop' EXIT
# driving LOG: the pilot's steering is tried out, the car goes (4 s from the
# start; a scan before it slowed a car that stood).
driving() {
  for _ in $(seq 1 80); do
    grep -q 'ok: calibrate steer' "$1" && return 0
    kill -0 "$driver" 2>/dev/null || break
    sleep 0.25
  done
  fail "the car did not start: $(tail -2 "$1" | tr '\n' ' ')"
}
# scanned WHO SPEED: our car, driven by us at SPEED with the partner's V in
# it, and WHO (ours or partner) scans for 5 s.
scanned() {
  local who=$1 speed=$2 say=cmd slows=expect_partner
  if [ "$who" = partner ]; then say=pcmd slows=expect; fi
  # (62 m up is that street's own height, over the test field's: the road is
  # straight there for 300 m, fixtures.txt.)
  at jumps-street
  wheel=ours
  take_car
  await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
  pcmd vehicle ride
  await_value seated '~' ' seat_(front_right|back_left|back_right) ' 15 mounted player "$pid"
  pause 2 # settle: the seat's entry animation ends (no line says it)
  {
    echo 'limit 60'
    echo 'needs veh == 1'
    echo 'calibrate steer'
    echo "drive $(road 290) speed $speed"
  } >"$out/scan-drive.pilot"
  # Both games record the ride: the engine's dilation, what is sent and drawn.
  cmd vehicle ride record 20
  expect 'vehicle ride record: 20(\.0+)? s, started' 5
  pcmd vehicle ride record 20
  expect_partner 'vehicle ride record: 20(\.0+)? s, started' 5
  $game pilot run "$out/scan-drive.pilot" >"$out/pilot-$who-$speed.log" 2>&1 &
  driver=$!
  driving "$out/pilot-$who-$speed.log"
  pause 4 # settle: up to its speed before the scan (time-based; the way below says it)
  way "before the scan at $speed m/s" 1 "$((speed / 2))" "$((speed * 4))"
  mark
  pmark
  $say time scan "$scan" 5
  scans=$((scans + 1))
  $slows 'time: our V slowed to 0\.0[0-9]*, our world with it .in another V.s bubble, a scanner.s.' 3
  pause 1 # settle: slowed on both games, the news and the first tenth of a second gone
  way "$who scans at $speed m/s" 1 0 3
  shotpair "pair-scan-bubble-$who-$speed"
  $slows 'time: our V back to its own speed after [0-9]' 8
  pause 1 # settle: the car at its speed again on both games
  way "after the scan at $speed m/s" 1 "$((speed / 2))" "$((speed * 4))"
  car_apart "after-$who-$speed" 8 1
  wait "$driver" || note "our drive: $(tail -1 "$out/pilot-$who-$speed.log")"
  # (One drive a scenario: a car called while it is out stays where it
  # stopped, at the end of the road, `garage dismiss` or not, 2026-12-24.)
  scan_off
  await_value gone = none 20 mounted player "$pid"
  reject 'watchdog: game thread silent'
  reject_partner 'watchdog: game thread silent'
}
ensure host
partner_join
pid=$(since | grep -oE 'joined \(player [0-9]+' | tail -1 | grep -oE '[0-9]+$')
note "the partner is player $pid"
cmd god on
pcmd god on
cmd police off
expect 'police: off for the test' 5
# pair-scan-bubble-fast, pair-scan-bubble-driver: one drive alone.
if [ -n "${SCANNED:-}" ]; then
  # shellcheck disable=SC2086 # (WHO SPEED, two words)
  scanned $SCANNED
  cmd god off
  pcmd god off
  happened "$scans" 'scans with the other V near or aboard'
  return 0
fi
# ---- on foot: within 150 m and beyond ----
read -r x y z yaw <<<"$(spot test-field)"
at test-field
pat "$x $(awk -v y="$y" 'BEGIN { print y + 40 }') $z $yaw"
pmark
cmd time scan "$scan" 80
scans=$((scans + 1))
expect_partner 'time: our V slowed to 0\.0[0-9]*, our world with it .in another V.s bubble, a scanner.s.' 5
pmark
pat drake-ave
expect_partner 'time: our V back to its own speed' 20
pause 3 # settle: landed beyond the bubble, 700 m off
reject_partner 'time: our V slowed to'
pmark
pat "$x $(awk -v y="$y" 'BEGIN { print y + 40 }') $z $yaw"
expect_partner 'time: our V slowed to 0\.0[0-9]*, our world with it' 30
pmark
# A scan holds as long as it lasts: the partner in reach all along is still
# slowed 10 s on (the scanner's sign of life every 2 s; without it 5 s).
pause 10 # measure: longer than a bubble holds without that sign
reject_partner 'time: our V back to its own speed|bubble ended here'
pquery slow_still dilation
expect_value "$slow_still" = yes
cmd test reset
expect_partner 'time: our V back to its own speed after [0-9]' 10
# ---- one car, its passenger scans ----
scanned partner 10
# ---- a car of its own inside the bubble ----
at jumps-street
pat jumps-street
wheel=partner
take_car partner
await_value pdriver '~' ' seat_front_left ' 30 mounted player "$pid"
{
  echo 'limit 60'
  echo 'needs veh == 1'
  echo 'calibrate steer'
  echo "drive $(road 140) speed 12"
} >"$out/scan-drive.pilot"
pgame pilot run "$out/scan-drive.pilot" >"$out/pilot-second.log" 2>&1 &
driver=$!
driving "$out/pilot-second.log"
pause 3 # settle: the partner's car on its way (time-based)
way "a second car before the scan" "$pid" 5 48
mark
pmark
cmd time scan "$scan" 4
scans=$((scans + 1))
expect_partner 'time: our V slowed to 0\.0[0-9]*, our world with it' 3
pause 1 # settle: slowed on both games
way "a second car in the bubble" "$pid" 0 2
shotpair pair-scan-bubble-second-car
expect_partner 'time: our V back to its own speed after [0-9]' 8
wait "$driver" || note "the partner's drive: $(tail -1 "$out/pilot-second.log")"
happened "$scans" 'scans with the other V near or aboard'
scan_off
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
