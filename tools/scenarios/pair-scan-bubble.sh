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
# way NAME PLAYER LEAST MOST: how far that player's car goes in a second, on
# both games: between LEAST and MOST metres (over the time that went by
# between the queries: some two seconds, taken for one until 2026-12-26).
way() {
  local name=$1 who=$2 least=$3 most=$4 from1='' to1='' from2='' to2='' here there t0 t1
  t0=${EPOCHREALTIME/,/.}
  query from1 car player "$who"
  pquery from2 car player "$who"
  pause 1 # settle: the second the way is measured over (time-based)
  t1=${EPOCHREALTIME/,/.}
  query to1 car player "$who"
  pquery to2 car player "$who"
  here=$(metres "$from1" "$to1" | awk -v a="$t0" -v b="$t1" '{ printf "%.2f", $1 / (b - a) }')
  there=$(metres "$from2" "$to2" | awk -v a="$t0" -v b="$t1" '{ printf "%.2f", $1 / (b - a) }')
  note "$name: player $who's car went $here m a second on our game, $there on the partner's (between $least and $most)"
  way1=$here
  awk -v h="$here" -v t="$there" -v l="$least" -v m="$most" 'BEGIN { exit !(h >= l && t >= l && h <= m && t <= m) }' ||
    case $name in
    # (2026-12-24) the car not up to its speed before any scan: the
    # drive, not the bubble (a shop front at kabuki-east-road)
    'before the scan'* | 'a second car before'*) fail "not staged: $name: $here m on our game, $there m on the partner's, not between $least and $most" ;;
    *) fail "$name: $here m on our game, $there m on the partner's, not between $least and $most" ;;
    esac
}
# SCAN_AT: the drives' start (a fixture): our car is called there and driven by
# the game's AutoDrive, which keeps to the road.
SCAN_AT=${SCAN_AT:-test-field}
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
# drive_file LEAST: the drive's routine: LEAST m/s reached, then 25 s more.
drive_file() {
  printf '%s\n' 'limit 110' 'needs veh == 1' \
    'until autoavail == 1 timeout 15' 'act autodrive on' 'until auto == 1 timeout 5' \
    "until speed > $1 timeout 60" 'wait 25' 'optional act autodrive off' >"$out/scan-drive.pilot"
}
# driving LOG: the car goes at the speed the drive waits for (a scan before it
# slowed a car that stood).
driving() {
  for _ in $(seq 1 280); do
    ! grep -q 'ok: until speed' "$1" || return 0
    kill -0 "$driver" 2>/dev/null || break
    sleep 0.25
  done
  fail "not staged: the car did not get up to its speed: $(grep -E 'FAIL|ok:' "$1" | tail -1)"
}
# ride_file NAME DIR TO: a game's ride record, here.
ride_file() {
  [ -n "$1" ] || fail "no ride record named in the log"
  # shellcheck disable=SC2154 # (tools/scenario.sh)
  remote "cat '$2/red4ext/plugins/tandem/recordings/$1'" >"$3" || fail "no $1 to read"
}
# scanned WHO SPEED: our car, driven by us at SPEED with the partner's V in
# it, and WHO (ours or partner) scans for 5 s.
scanned() {
  local who=$1 speed=$2 say=cmd slows=expect_partner
  if [ "$who" = partner ]; then say=pcmd slows=expect; fi
  at "$SCAN_AT"
  wheel=ours
  take_car
  await_pvalue pdriver '~' ' seat_front_left ' 30 mounted player 1
  pcmd vehicle ride
  await_value seated '~' ' seat_(front_right|back_left|back_right) ' 15 mounted player "$pid"
  pause 2 # settle: the seat's entry animation ends (no line says it)
  # At least 10 m/s when the scan begins, 16 where 25 is asked.
  local least=8 v slow
  drive_file 10
  if [ "$speed" -ge 25 ]; then
    least=14
    drive_file 16
  fi
  $game pilot run "$out/scan-drive.pilot" >"$out/pilot-$who-$speed.log" 2>&1 &
  driver=$!
  driving "$out/pilot-$who-$speed.log"
  # Both games record the ride: the engine's dilation, what is sent and drawn.
  cmd vehicle ride record 20
  expect 'vehicle ride record: 20(\.0+)? s, started' 5
  pcmd vehicle ride record 20
  expect_partner 'vehicle ride record: 20(\.0+)? s, started' 5
  # Judged at the speed the car has when the scan begins, the limits scaled to
  # it.
  way "before the scan (asked $speed m/s)" 1 "$least" 100
  v=$way1
  slow=$(awk -v v="$v" 'BEGIN { s = v * 0.15; printf "%.2f", s < 1 ? 1 : s }')
  note "the car at $v m/s when the scan begins: in the bubble 0 to $slow m, then its speed again"
  mark
  pmark
  $say time scan "$scan" 5
  scans=$((scans + 1))
  $slows 'time: our V slowed to 0\.0[0-9]*, our world with it .in another V.s bubble, a scanner.s.' 3
  pause 1 # settle: slowed on both games, the news and the first tenth of a second gone
  way "$who scans at $v m/s" 1 0 "$slow"
  shotpair "pair-scan-bubble-$who-$speed"
  $slows 'time: our V back to its own speed after [0-9]' 8
  # By the two games' own records, frame by frame (tools/ride-scan.py): the
  # car comes out at the speed it went in its slowed world, and its copy goes
  # on with it (6.75 m behind until 2026-12-26). The metres between two
  # queries said neither: they are two seconds apart, and the drive's road
  # turns back on itself there.
  expect 'ride record: [0-9]+ rows to ' 25
  expect_partner 'ride record: [0-9]+ rows to ' 5
  ride_file "$(since | grep -oE 'ride-[0-9]+\.csv' | tail -1)" "$dir" "$out/ride-ours.csv"
  ride_file "$(psince | grep -oE 'ride-[0-9]+\.csv' | tail -1)" "$pdir" "$out/ride-partner.csv"
  local judged code=0
  judged=$(python3 tools/ride-scan.py "$out/ride-ours.csv" --keeps 0.8) || code=$?
  [ "$code" != 2 ] || fail "not staged: after the scan: $judged"
  [ "$code" = 0 ] || fail "after the scan: $judged"
  note "after the scan: $judged"
  judged=$(python3 tools/ride-scan.py "$out/ride-partner.csv" --off 1.5) || fail "after the scan, the partner's: $judged"
  note "after the scan, the partner's: $judged"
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
at "$SCAN_AT"
# The partner 7 m beside ours, never on its spot: one V held inside the other's
# body does not move.
pat "$(spot "$SCAN_AT" | awk '{ print $1 + 7, $2, $3, $4 }')"
wheel=partner
take_car partner
await_value pdriver '~' ' seat_front_left ' 30 mounted player "$pid"
drive_file 8
pgame pilot run "$out/scan-drive.pilot" >"$out/pilot-second.log" 2>&1 &
driver=$!
driving "$out/pilot-second.log"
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
