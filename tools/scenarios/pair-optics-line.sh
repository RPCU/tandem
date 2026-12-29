# Two games over a real line (tandem-peer shape between them), through a partner's eyes: the picture stays smooth and at the head while our V walks, sprints and drives off, by the numbers the partner's game counts
# shellcheck shell=bash disable=SC2317,SC2154
# needs two games
# regression: passed in game 2026-12-27 18:04, the ordinary line
# remote-views.md, "Through a partner's optics". The line: OPTICS_LINE=good,
# ordinary (as nothing is given) or bad; one run each. The numbers are the
# partner's "views end" line (optics::LookStats), noted whole for each look.
# shellcheck disable=SC2034 # (PARTNER_JOIN_ADDRESS: read by partner_join)
line=${OPTICS_LINE:-ordinary}
case $line in
good) flags='--latency 15 --jitter 5' jolt=15 rate=18 off=1.0 ;;
ordinary) flags='--latency 45 --jitter 15 --loss 2 --burst 2 --reorder 1' jolt=30 rate=16 off=1.1 ;;
bad) flags='--latency 80 --jitter 30 --loss 8 --burst 3 --reorder 2' jolt=60 rate=14 off=1.5 ;;
*) fail "not staged: OPTICS_LINE is good, ordinary or bad, not $line" ;;
esac
shape_port=${SHAPE_PORT:-27450}
ensure host
anya_ip=$(getent ahostsv4 "${GAME_HOST:-anya}" | awk 'NR == 1 { print $1 }')
here_ip=$(ip -4 -o route get "$anya_ip" | awk '{ for (i = 1; i < NF; i++) if ($i == "src") print $(i + 1) }')
mkdir -p "$out"
# shellcheck disable=SC2086 # (the flags, split)
nohup build/linux/peer/tandem-peer shape "$shape_port" "$anya_ip:$game_port" $flags >"$out/shape.log" 2>&1 &
shaper=$!
peer_started "$shaper"
# (The harness's own trap goes with it: tools/scenario.sh.)
trap 'kill $shaper 2>/dev/null || true; phase_report; early_stop; mirrors_stop; relay_stop' EXIT
expect_peer '^shape: ' 11 "$out/shape.log" 0
PARTNER_JOIN_ADDRESS="$here_ip:$shape_port"
at test-field
partner_join
cmd god on
pcmd god on
cmd police off
expect 'police: off for the test' 5
pat "$(spot test-field | awk '{ print $1 + 7, $2 - 4, $3, $4 }')"
expect 'comms: link with [^ ]+: [0-2] -> 3' 20
staged
# number LINE WORDS: the number before WORDS in a "views end" line.
number() { grep -oE "[0-9.]+ $2" <<<"$1" | head -1 | grep -oE '^[0-9.]+'; }
# judged NAME JOLT: the look that ended, by its line.
judged() {
  local said held frames
  pawait "optics: player 1's views end" 10 >/dev/null || fail "$1: the partner's game never said how its look went"
  said=$(psince | grep -oE "optics: player 1's views end .*" | tail -1)
  note "$line line, $1: ${said#*: }"
  frames=$(number "$said" frames)
  held=$(number "$said" held)
  expect_value "$frames" '>=' 200
  expect_value "$(number "$said" 'a second')" '>=' "$rate"
  # The picture held for a hundredth of the frames at most.
  expect_value "$((held * 100))" '<=' "$frames"
  expect_value "$(grep -oE 'jolt [0-9]+' <<<"$said" | grep -oE '[0-9]+')" '<=' "$2"
}
# ---- on foot: a square walked and sprinted, some 40 s ----
mark
pmark
pcmd optics look
expect_partner 'optics: watching through the partner.s camera \(fov [0-9.]+\)' 10
$game pilot run tools/pilot/routines/walk-square.pilot >"$out/pilot-walk.log" 2>&1 &
walker=$!
worst=0
for _ in 1 2 3 4 5 6; do
  pause 4 # measure: the picture's place, along the walk
  pquery at optics eyes
  expect_value "$at" '~' '^[0-9.]+ m on foot$'
  worst=$(awk -v a="$worst" -v b="${at%% *}" 'BEGIN { print (a + 0 > b + 0 ? a : b) }')
done
wait "$walker" || note "our V's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-walk.log" | tail -2 | tr '\n' ' ')"
reject_partner 'optics: our own eyes again'
pcmd optics off
expect_partner 'optics: our own eyes again \(Optics-Left\)' 5
judged 'on foot' "$jolt"
note "on foot the picture at most $worst m from the head (0.3 m ahead of it by design)"
expect_value "$worst" '<=' "$off"
# ---- a second look at the same partner, 12 s after ----
# (The first look's last view, 12 s old, ended it as it began, 2026-12-27.)
pause 12 # measure: past the 3 s a look waits for a view
pmark
pcmd optics look
expect_partner 'optics: watching through the partner.s camera \(fov [0-9.]+\)' 10
pause 4 # measure: past the 3 s, its rules asked 4 times a second
reject_partner 'optics: our own eyes again'
pquery at optics eyes
expect_value "$at" '~' '^[0-9.]+ m on foot$'
pcmd optics off
expect_partner 'optics: our own eyes again \(Optics-Left\)' 5
# ---- our car, off at speed until the look ends by the distance ----
take_car
await_value driver '~' ' seat_front_left ' 30 mounted
await_pvalue pdriver '~' ' seat_front_left ' 20 mounted player 1
pmark
pcmd optics look
expect_partner "optics: the look passes through the partner's vehicle" 10
$game pilot run tools/pilot/routines/autodrive.pilot >"$out/pilot-drive.log" 2>&1 ||
  note "our V's pilot: $(grep -E 'FAIL|WARN' "$out/pilot-drive.log" | tail -2 | tr '\n' ' ')"
psince | has 'optics: our own eyes again' || pcmd optics off
expect_partner 'optics: our own eyes again \(Optics-(Far|Left)\)' 5
# (A car brakes and is hit: no bar for its jolts but the bad line's own.)
judged 'in our car' 100
note "link: $(grep -E '^shape: [0-9]+ passed' "$out/shape.log" | tail -1 | sed 's/^shape: //')"
cmd god off
pcmd god off
reject 'watchdog: game thread silent'
reject_partner 'watchdog: game thread silent'
